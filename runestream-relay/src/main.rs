mod models;
mod routes;
mod state;
mod twitch;
mod youtube;

use state::AppState;

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    let _ = dotenvy::dotenv();

    tracing_subscriber::fmt()
        .with_env_filter(tracing_subscriber::EnvFilter::from_default_env())
        .init();

    let state = AppState::new();
    tokio::spawn(routes::run_sweeper(state.clone()));
    tokio::spawn(twitch::helix::run_batched_live_status_poller(state.clone()));
    let app = routes::router(state);

    let addr = std::env::var("BIND_ADDR").unwrap_or_else(|_| "0.0.0.0:8080".to_string());
    let listener = tokio::net::TcpListener::bind(&addr).await?;
    tracing::info!(%addr, "runestream relay listening");
    axum::serve(listener, app).await?;

    Ok(())
}
