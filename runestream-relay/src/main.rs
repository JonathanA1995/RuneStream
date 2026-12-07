mod emote_channels;
mod models;
mod persist;
mod routes;
mod state;
mod twitch;
mod youtube;

use axum_server::tls_rustls::RustlsConfig;
use state::AppState;

const TOKEN_REFRESH_INTERVAL: std::time::Duration = std::time::Duration::from_secs(300);

async fn run_token_refresh_loop(state: std::sync::Arc<AppState>) {
    loop {
        tokio::time::sleep(TOKEN_REFRESH_INTERVAL).await;
        let now = chrono::Utc::now().timestamp();
        for auth in state.token_store.all() {
            if auth.expires_at - now > 600 {
                continue;
            }
            match twitch::oauth::refresh_access_token(&state, &auth).await {
                Ok(refreshed) => {
                    if let Err(err) = state.token_store.upsert(refreshed) {
                        tracing::warn!(%err, "failed to persist refreshed token");
                    }
                }
                Err(err) => {
                    tracing::warn!(login = %auth.broadcaster_login, %err, "failed to refresh twitch token");
                }
            }
        }
    }
}

async fn build_tls_config() -> anyhow::Result<RustlsConfig> {
    let cert_path = std::env::var("TLS_CERT_PATH").unwrap_or_else(|_| "../certs/localhost.pem".to_string());
    let key_path = std::env::var("TLS_KEY_PATH").unwrap_or_else(|_| "../certs/localhost-key.pem".to_string());

    if std::path::Path::new(&cert_path).exists() && std::path::Path::new(&key_path).exists() {
        tracing::info!(cert_path, key_path, "using persistent TLS certificate");
        return Ok(RustlsConfig::from_pem_file(&cert_path, &key_path).await?);
    }

    tracing::warn!(
        cert_path,
        key_path,
        "no persistent TLS certificate found, generating an untrusted self-signed one for this run"
    );
    let rcgen::CertifiedKey { cert, key_pair } =
        rcgen::generate_simple_self_signed(vec!["localhost".to_string()])?;
    let cert_der = cert.der().to_vec();
    let key_der = key_pair.serialize_der();
    Ok(RustlsConfig::from_der(vec![cert_der], key_der).await?)
}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    let _ = dotenvy::dotenv();

    tracing_subscriber::fmt()
        .with_env_filter(tracing_subscriber::EnvFilter::from_default_env())
        .init();

    let state = AppState::new()?;
    tokio::spawn(routes::run_sweeper(state.clone()));
    tokio::spawn(run_token_refresh_loop(state.clone()));
    for auth in state.token_store.all() {
        tokio::spawn(twitch::eventsub::start_for_streamer(state.clone(), auth.broadcaster_login));
    }
    tokio::spawn(twitch::helix::run_batched_live_status_poller(state.clone()));
    let app = routes::router(state);

    let port = std::env::var("BIND_PORT").unwrap_or_else(|_| "8080".to_string());
    let ipv4_addr = format!("0.0.0.0:{port}");
    let ipv6_addr = format!("[::]:{port}");

    let ipv4_listener = tokio::net::TcpListener::bind(&ipv4_addr).await?;
    tracing::info!(addr = %ipv4_addr, "runestream relay listening (ipv4, http)");

    let ipv6_listener = tokio::net::TcpListener::bind(&ipv6_addr).await.ok();
    if ipv6_listener.is_some() {
        tracing::info!(addr = %ipv6_addr, "runestream relay listening (ipv6, http)");
    } else {
        tracing::warn!("could not bind ipv6 http listener, continuing ipv4-only for http");
    }

    let https_port = std::env::var("OAUTH_CALLBACK_PORT").unwrap_or_else(|_| "8443".to_string());
    let tls_config = build_tls_config().await?;
    let https_ipv4_addr: std::net::SocketAddr = format!("0.0.0.0:{https_port}").parse()?;
    let https_ipv6_addr: std::net::SocketAddr = format!("[::]:{https_port}").parse()?;

    tracing::info!(addr = %https_ipv4_addr, "runestream relay listening (ipv4, https, oauth callback only)");
    tracing::info!(addr = %https_ipv6_addr, "runestream relay listening (ipv6, https, oauth callback only)");

    {
        let app = app.clone();
        tokio::spawn(async move {
            if let Err(err) = axum::serve(ipv4_listener, app).await {
                tracing::error!(%err, "ipv4 http server error");
            }
        });
    }

    if let Some(ipv6_listener) = ipv6_listener {
        let app = app.clone();
        tokio::spawn(async move {
            if let Err(err) = axum::serve(ipv6_listener, app).await {
                tracing::error!(%err, "ipv6 http server error");
            }
        });
    }

    {
        let app = app.clone();
        let tls_config = tls_config.clone();
        tokio::spawn(async move {
            if let Err(err) = axum_server::bind_rustls(https_ipv4_addr, tls_config)
                .serve(app.into_make_service())
                .await
            {
                tracing::error!(%err, "ipv4 https server error");
            }
        });
    }

    {
        tokio::spawn(async move {
            if let Err(err) = axum_server::bind_rustls(https_ipv6_addr, tls_config)
                .serve(app.into_make_service())
                .await
            {
                tracing::error!(%err, "ipv6 https server error");
            }
        });
    }

    std::future::pending::<()>().await;
    Ok(())
}
