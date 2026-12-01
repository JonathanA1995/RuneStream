use std::sync::atomic::Ordering;
use std::sync::Arc;
use std::time::Duration;

use axum::extract::{Query, State};
use axum::http::StatusCode;
use axum::routing::{get, post};
use axum::{Json, Router};

use crate::models::{
    ChannelRef, CheckRequest, CheckResponse, CheckResponseEntry, ChatQuery, ChatResponse, Platform,
};
use crate::state::{AppState, ChannelState};
use crate::{twitch, youtube};

const SWEEP_INTERVAL: Duration = Duration::from_secs(5);

pub fn router(state: Arc<AppState>) -> Router {
    Router::new()
        .route("/check", post(check))
        .route("/chat", get(chat))
        .with_state(state)
}

fn spawn_pollers(state: Arc<AppState>, platform: Platform, channel: String, channel_state: Arc<ChannelState>) {
    if channel_state.started.swap(true, Ordering::SeqCst) {
        return;
    }
    let cancel = channel_state.cancel.clone();
    match platform {
        Platform::Twitch => {
            tokio::spawn(twitch::helix::run_live_status_poller(
                state.clone(),
                channel.clone(),
                channel_state.clone(),
                cancel.clone(),
            ));
            tokio::spawn(twitch::irc::run_chat_reader(channel, channel_state, cancel));
        }
        Platform::Youtube => {
            tokio::spawn(youtube::run_poller(state, channel, channel_state, cancel));
        }
    }
}

fn get_or_create(state: &Arc<AppState>, key: (Platform, String)) -> Arc<ChannelState> {
    state
        .channels
        .entry(key.clone())
        .or_insert_with(|| Arc::new(ChannelState::new()))
        .clone()
}

async fn check(
    State(state): State<Arc<AppState>>,
    Json(req): Json<CheckRequest>,
) -> Json<CheckResponse> {
    let mut channels = Vec::with_capacity(req.channels.len());

    for ChannelRef { platform, channel } in req.channels {
        let normalized = platform.normalize_channel(&channel);
        let key = (platform, normalized.clone());
        let channel_state = get_or_create(&state, key.clone());

        channel_state.touch_live();
        spawn_pollers(state.clone(), platform, normalized.clone(), channel_state.clone());

        let live = channel_state.live.read().await.clone();
        channels.push(CheckResponseEntry {
            platform,
            channel: normalized,
            live,
        });
    }

    Json(CheckResponse { channels })
}

async fn chat(
    State(state): State<Arc<AppState>>,
    Query(q): Query<ChatQuery>,
) -> Result<Json<ChatResponse>, StatusCode> {
    let key = (q.platform, q.platform.normalize_channel(&q.channel));
    let channel_state = get_or_create(&state, key.clone());

    channel_state.touch_chat();
    spawn_pollers(state.clone(), key.0, key.1, channel_state.clone());

    let (messages, next_cursor) = channel_state.chat.lock().await.since(q.since);
    Ok(Json(ChatResponse {
        messages,
        next_cursor,
    }))
}

pub async fn run_sweeper(state: Arc<AppState>) {
    loop {
        tokio::time::sleep(SWEEP_INTERVAL).await;

        let stale: Vec<_> = state
            .channels
            .iter()
            .filter(|entry| !entry.value().wants_anything())
            .map(|entry| entry.key().clone())
            .collect();

        for key in stale {
            if let Some((_, channel_state)) = state.channels.remove(&key) {
                channel_state.cancel.cancel();
                tracing::info!(platform = %key.0, channel = %key.1, "swept idle channel");
            }
        }
    }
}
