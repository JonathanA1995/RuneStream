use std::collections::HashMap;
use std::sync::Arc;
use std::time::{Duration, Instant};

use serde::Deserialize;

use crate::models::{LiveStatus, Platform};
use crate::state::{AppState, TwitchAppToken};

const POLL_INTERVAL: Duration = Duration::from_secs(60);
const BATCH_SIZE: usize = 100;

#[derive(Deserialize)]
struct TokenResponse {
    access_token: String,
    expires_in: u64,
}

#[derive(Deserialize)]
struct StreamsResponse {
    data: Vec<StreamData>,
}

#[derive(Deserialize)]
struct StreamData {
    user_login: String,
    title: String,
    viewer_count: u64,
    started_at: chrono::DateTime<chrono::Utc>,
}

pub(crate) async fn get_app_token(state: &AppState) -> anyhow::Result<String> {
    let mut guard = state.twitch_app_token.lock().await;
    if let Some(existing) = guard.as_ref() {
        if existing.expires_at > Instant::now() {
            return Ok(existing.token.clone());
        }
    }

    let resp: TokenResponse = state
        .http
        .post("https://id.twitch.tv/oauth2/token")
        .query(&[
            ("client_id", state.twitch_client_id.as_str()),
            ("client_secret", state.twitch_client_secret.as_str()),
            ("grant_type", "client_credentials"),
        ])
        .send()
        .await?
        .error_for_status()?
        .json()
        .await?;

    let expires_at = Instant::now() + Duration::from_secs(resp.expires_in.saturating_sub(60));
    let token = resp.access_token.clone();
    *guard = Some(TwitchAppToken {
        token: resp.access_token,
        expires_at,
    });
    Ok(token)
}

async fn fetch_live_statuses(state: &AppState, logins: &[String]) -> anyhow::Result<HashMap<String, LiveStatus>> {
    let token = get_app_token(state).await?;
    let query: Vec<(&str, &str)> = logins.iter().map(|l| ("user_login", l.as_str())).collect();

    let resp: StreamsResponse = state
        .http
        .get("https://api.twitch.tv/helix/streams")
        .query(&query)
        .query(&[("first", "100")])
        .header("Client-Id", &state.twitch_client_id)
        .header("Authorization", format!("Bearer {token}"))
        .send()
        .await?
        .error_for_status()?
        .json()
        .await?;

    Ok(resp
        .data
        .into_iter()
        .map(|s| {
            (
                s.user_login.to_lowercase(),
                LiveStatus {
                    is_live: true,
                    title: Some(s.title),
                    viewer_count: Some(s.viewer_count),
                    started_at: Some(s.started_at),
                },
            )
        })
        .collect())
}

#[derive(Deserialize)]
struct UsersResponse {
    data: Vec<serde_json::Value>,
}

pub(crate) async fn user_exists(state: &AppState, login: &str) -> anyhow::Result<bool> {
    let token = get_app_token(state).await?;
    let resp: UsersResponse = state
        .http
        .get("https://api.twitch.tv/helix/users")
        .query(&[("login", login)])
        .header("Client-Id", &state.twitch_client_id)
        .header("Authorization", format!("Bearer {token}"))
        .send()
        .await?
        .error_for_status()?
        .json()
        .await?;
    Ok(!resp.data.is_empty())
}

pub async fn run_batched_live_status_poller(state: Arc<AppState>) {
    loop {
        tokio::time::sleep(POLL_INTERVAL).await;

        let active: Vec<(String, Arc<crate::state::ChannelState>)> = state
            .channels
            .iter()
            .filter(|entry| entry.key().0 == Platform::Twitch && entry.value().wants_live())
            .map(|entry| (entry.key().1.clone(), entry.value().clone()))
            .collect();

        for chunk in active.chunks(BATCH_SIZE) {
            let logins: Vec<String> = chunk.iter().map(|(login, _)| login.clone()).collect();
            match fetch_live_statuses(&state, &logins).await {
                Ok(live_map) => {
                    for (login, channel_state) in chunk {
                        let status = live_map.get(login).cloned().unwrap_or_default();
                        *channel_state.live.write().await = status;
                    }
                }
                Err(err) => {
                    tracing::warn!(%err, count = chunk.len(), "twitch batched live-status poll failed");
                }
            }
        }
    }
}
