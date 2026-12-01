use std::sync::Arc;
use std::time::{Duration, Instant};

use serde::Deserialize;
use tokio_util::sync::CancellationToken;

use crate::models::LiveStatus;
use crate::state::{AppState, ChannelState, TwitchAppToken};

const POLL_INTERVAL: Duration = Duration::from_secs(60);
const IDLE_CHECK_INTERVAL: Duration = Duration::from_secs(5);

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
    title: String,
    viewer_count: u64,
    started_at: chrono::DateTime<chrono::Utc>,
}

async fn get_app_token(state: &AppState) -> anyhow::Result<String> {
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

async fn fetch_live_status(state: &AppState, channel: &str) -> anyhow::Result<LiveStatus> {
    let token = get_app_token(state).await?;
    let resp: StreamsResponse = state
        .http
        .get("https://api.twitch.tv/helix/streams")
        .query(&[("user_login", channel)])
        .header("Client-Id", &state.twitch_client_id)
        .header("Authorization", format!("Bearer {token}"))
        .send()
        .await?
        .error_for_status()?
        .json()
        .await?;

    Ok(match resp.data.into_iter().next() {
        Some(s) => LiveStatus {
            is_live: true,
            title: Some(s.title),
            viewer_count: Some(s.viewer_count),
            started_at: Some(s.started_at),
        },
        None => LiveStatus::default(),
    })
}

pub async fn run_live_status_poller(
    state: Arc<AppState>,
    channel: String,
    channel_state: Arc<ChannelState>,
    cancel: CancellationToken,
) {
    loop {
        if cancel.is_cancelled() {
            return;
        }

        if !channel_state.wants_live() {
            if sleep_or_cancel(IDLE_CHECK_INTERVAL, &cancel).await {
                return;
            }
            continue;
        }

        match fetch_live_status(&state, &channel).await {
            Ok(status) => *channel_state.live.write().await = status,
            Err(err) => tracing::warn!(%channel, %err, "twitch live-status poll failed"),
        }

        if sleep_or_cancel(POLL_INTERVAL, &cancel).await {
            return;
        }
    }
}

async fn sleep_or_cancel(dur: Duration, cancel: &CancellationToken) -> bool {
    tokio::select! {
        _ = tokio::time::sleep(dur) => false,
        _ = cancel.cancelled() => true,
    }
}
