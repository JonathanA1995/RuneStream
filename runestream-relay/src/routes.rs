use std::sync::atomic::Ordering;
use std::sync::Arc;
use std::time::Duration;

use axum::extract::{Path, Query, State};
use axum::http::{HeaderMap, StatusCode};
use axum::response::{Html, IntoResponse, Redirect};
use axum::routing::{get, post};
use axum::{Json, Router};
use serde::Deserialize;
use tower_http::cors::CorsLayer;

use crate::models::{
    event_settings_with_defaults, ChannelRef, CheckRequest, CheckResponse, CheckResponseEntry,
    ChatQuery, ChatResponse, EventSettingsMap, EventsResponse, ItemNameResponse,
    JagexCatalogueDetailResponse, LoadoutSnapshot, Platform, SendChatRequest,
};
use crate::state::{AppState, ChannelState};
use crate::twitch::oauth::{self, PairingStatus};
use crate::{twitch, youtube};

const SWEEP_INTERVAL: Duration = Duration::from_secs(5);

pub fn router(state: Arc<AppState>) -> Router {
    Router::new()
        .route("/check", post(check))
        .route("/chat", get(chat))
        .route("/pair/start", post(pair_start))
        .route("/pair/status", get(pair_status))
        .route("/pair/disconnect", post(pair_disconnect))
        .route("/pair/callback", get(pair_callback))
        .route("/pair/{code}", get(pair_redirect))
        .route("/loadout/push", post(loadout_push))
        .route("/ext/loadout", get(ext_loadout))
        .route("/events/poll", get(events_poll))
        .route("/events/send-chat", post(send_chat))
        .route("/settings", get(plugin_settings))
        .route("/ext/settings", get(ext_settings_get).post(ext_settings_post))
        .route("/item-name", get(item_name))
        .layer(CorsLayer::permissive())
        .with_state(state)
}

fn bearer_token(headers: &HeaderMap) -> Option<&str> {
    headers
        .get(axum::http::header::AUTHORIZATION)
        .and_then(|value| value.to_str().ok())
        .and_then(|value| value.strip_prefix("Bearer "))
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

async fn pair_start(State(state): State<Arc<AppState>>) -> Json<serde_json::Value> {
    let code = oauth::start_pairing(&state);
    Json(serde_json::json!({
        "code": code,
        "verification_uri": format!("{}/pair/{}", oauth::relay_base_url(), code),
        "expires_in": oauth::PAIRING_TTL.as_secs(),
        "poll_interval": oauth::PAIRING_POLL_INTERVAL_SECS,
    }))
}

async fn pair_redirect(
    State(state): State<Arc<AppState>>,
    Path(code): Path<String>,
) -> axum::response::Response {
    let Some(handle) = state.pairings.get(&code) else {
        return Html("<p>This pairing code is invalid or has expired. Go back to the plugin and try connecting again.</p>").into_response();
    };
    let is_pending = matches!(handle.read().unwrap().status, PairingStatus::Pending);
    if !is_pending {
        return Html("<p>This pairing code has already been used or has expired. Go back to the plugin and try connecting again.</p>").into_response();
    }

    Redirect::temporary(&oauth::build_authorize_url(&state, &code)).into_response()
}

#[derive(Deserialize)]
struct CallbackQuery {
    #[serde(default)]
    code: Option<String>,
    state: String,
    #[serde(default)]
    error: Option<String>,
    #[serde(default)]
    error_description: Option<String>,
}

async fn pair_callback(
    State(state): State<Arc<AppState>>,
    Query(q): Query<CallbackQuery>,
) -> Html<String> {
    let code = q.state;
    let Some(handle) = state.pairings.get(&code) else {
        return Html("<p>This pairing session is invalid or has expired. Go back to the plugin and try connecting again.</p>".to_string());
    };

    if let Some(error) = q.error {
        let message = q.error_description.unwrap_or(error);
        handle.write().unwrap().status = PairingStatus::Error(message.clone());
        return Html(format!("<p>Twitch authorisation was not completed: {message}. You can close this tab and try again from the plugin.</p>"));
    }

    let Some(authorization_code) = q.code else {
        handle.write().unwrap().status = PairingStatus::Error("twitch did not return an authorization code".to_string());
        return Html("<p>Something went wrong talking to Twitch. You can close this tab and try again from the plugin.</p>".to_string());
    };

    match oauth::exchange_code_for_token(&state, &authorization_code).await {
        Ok((auth, plugin_token)) => {
            let broadcaster_login = auth.broadcaster_login.clone();
            if let Err(err) = state.token_store.upsert(auth) {
                tracing::warn!(%err, "failed to persist streamer auth");
                handle.write().unwrap().status = PairingStatus::Error("failed to save your connection, please try again".to_string());
                return Html("<p>Something went wrong saving your connection. You can close this tab and try again from the plugin.</p>".to_string());
            }
            tokio::spawn(twitch::eventsub::start_for_streamer(state.clone(), broadcaster_login.clone()));
            handle.write().unwrap().status = PairingStatus::Completed {
                broadcaster_login,
                plugin_token,
            };
            Html("<p>RuneStream is connected! You can close this tab and go back to the game.</p>".to_string())
        }
        Err(err) => {
            tracing::warn!(%err, "twitch oauth code exchange failed");
            handle.write().unwrap().status = PairingStatus::Error("failed to complete authorisation with twitch".to_string());
            Html("<p>Something went wrong completing authorisation with Twitch. You can close this tab and try again from the plugin.</p>".to_string())
        }
    }
}

#[derive(Deserialize)]
struct PairStatusQuery {
    code: String,
}

async fn pair_status(
    State(state): State<Arc<AppState>>,
    Query(q): Query<PairStatusQuery>,
) -> Json<serde_json::Value> {
    let Some(handle) = state.pairings.get(&q.code) else {
        return Json(serde_json::json!({ "status": "expired" }));
    };

    let status = handle.read().unwrap().status.clone();
    let body = match status {
        PairingStatus::Pending => serde_json::json!({ "status": "pending" }),
        PairingStatus::Completed {
            broadcaster_login,
            plugin_token,
        } => {
            drop(handle);
            state.pairings.remove(&q.code);
            serde_json::json!({
                "status": "completed",
                "broadcasterLogin": broadcaster_login,
                "pluginToken": plugin_token,
            })
        }
        PairingStatus::Expired => serde_json::json!({ "status": "expired" }),
        PairingStatus::Error(message) => serde_json::json!({ "status": "error", "error": message }),
    };
    Json(body)
}

async fn pair_disconnect(State(state): State<Arc<AppState>>, headers: HeaderMap) -> StatusCode {
    let Some(token) = bearer_token(&headers) else {
        return StatusCode::UNAUTHORIZED;
    };
    let hash = oauth::hash_token(token);
    let Some(auth) = state.token_store.get_by_plugin_token_hash(&hash) else {
        return StatusCode::UNAUTHORIZED;
    };

    if let Err(err) = state.token_store.remove(&auth.broadcaster_login) {
        tracing::warn!(%err, "failed to remove streamer auth on disconnect");
        return StatusCode::INTERNAL_SERVER_ERROR;
    }
    if let Some((_, cancel)) = state.eventsub_cancellations.remove(&auth.broadcaster_login) {
        cancel.cancel();
    }
    StatusCode::OK
}

async fn loadout_push(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    Json(mut snapshot): Json<LoadoutSnapshot>,
) -> StatusCode {
    let Some(token) = bearer_token(&headers) else {
        return StatusCode::UNAUTHORIZED;
    };
    let hash = oauth::hash_token(token);
    let Some(auth) = state.token_store.get_by_plugin_token_hash(&hash) else {
        return StatusCode::UNAUTHORIZED;
    };

    snapshot.updated_at = chrono::Utc::now().timestamp();
    state.loadouts.insert(auth.broadcaster_id, snapshot);
    StatusCode::OK
}

async fn ext_loadout(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
) -> Result<Json<LoadoutSnapshot>, StatusCode> {
    let Some(token) = bearer_token(&headers) else {
        return Err(StatusCode::UNAUTHORIZED);
    };
    if state.twitch_extension_secret.is_empty() {
        tracing::warn!("TWITCH_EXTENSION_SECRET is not configured, rejecting /ext/loadout");
        return Err(StatusCode::SERVICE_UNAVAILABLE);
    }
    let claims = twitch::ext_jwt::verify_extension_jwt(token, &state.twitch_extension_secret)
        .map_err(|_| StatusCode::UNAUTHORIZED)?;

    state
        .loadouts
        .get(&claims.channel_id)
        .map(|entry| Json(entry.clone()))
        .ok_or(StatusCode::NOT_FOUND)
}

async fn plugin_settings(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
) -> Result<Json<EventSettingsMap>, StatusCode> {
    let Some(token) = bearer_token(&headers) else {
        return Err(StatusCode::UNAUTHORIZED);
    };
    let hash = oauth::hash_token(token);
    let Some(auth) = state.token_store.get_by_plugin_token_hash(&hash) else {
        return Err(StatusCode::UNAUTHORIZED);
    };

    Ok(Json(event_settings_with_defaults(&auth.event_settings)))
}

fn require_broadcaster_jwt(
    state: &AppState,
    headers: &HeaderMap,
) -> Result<twitch::ext_jwt::ExtensionClaims, StatusCode> {
    let token = bearer_token(headers).ok_or(StatusCode::UNAUTHORIZED)?;
    if state.twitch_extension_secret.is_empty() {
        tracing::warn!("TWITCH_EXTENSION_SECRET is not configured, rejecting /ext/settings");
        return Err(StatusCode::SERVICE_UNAVAILABLE);
    }
    let claims = twitch::ext_jwt::verify_extension_jwt(token, &state.twitch_extension_secret)
        .map_err(|_| StatusCode::UNAUTHORIZED)?;
    if claims.role.as_deref() != Some("broadcaster") {
        return Err(StatusCode::FORBIDDEN);
    }
    Ok(claims)
}

async fn ext_settings_get(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
) -> Result<Json<EventSettingsMap>, StatusCode> {
    let claims = require_broadcaster_jwt(&state, &headers)?;

    let stored = state
        .token_store
        .get_by_broadcaster_id(&claims.channel_id)
        .map(|auth| auth.event_settings)
        .unwrap_or_default();
    Ok(Json(event_settings_with_defaults(&stored)))
}

async fn ext_settings_post(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    Json(incoming): Json<EventSettingsMap>,
) -> Result<StatusCode, StatusCode> {
    let claims = require_broadcaster_jwt(&state, &headers)?;

    let Some(mut auth) = state.token_store.get_by_broadcaster_id(&claims.channel_id) else {
        return Err(StatusCode::NOT_FOUND);
    };

    auth.event_settings = event_settings_with_defaults(&incoming);
    if let Err(err) = state.token_store.upsert(auth) {
        tracing::warn!(%err, "failed to persist event settings");
        return Err(StatusCode::INTERNAL_SERVER_ERROR);
    }
    Ok(StatusCode::OK)
}

#[derive(Deserialize)]
struct EventsPollQuery {
    channel: String,
    // Missing entirely (not just absent/0) means "start from now, don't
    // replay a backlog" - distinct from `since=0` which would mean
    // "everything buffered so far".
    since: Option<u64>,
}

async fn events_poll(
    State(state): State<Arc<AppState>>,
    Query(q): Query<EventsPollQuery>,
) -> Json<EventsResponse> {
    let buffer = state.get_or_create_event_buffer(&q.channel);
    let guard = buffer.lock().await;

    let (events, next_cursor) = match q.since {
        Some(cursor) => guard.since(cursor),
        None => (Vec::new(), guard.latest_cursor()),
    };
    Json(EventsResponse { events, next_cursor })
}

async fn send_chat(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    Json(req): Json<SendChatRequest>,
) -> StatusCode {
    let Some(token) = bearer_token(&headers) else {
        return StatusCode::UNAUTHORIZED;
    };
    let hash = oauth::hash_token(token);
    let Some(auth) = state.token_store.get_by_plugin_token_hash(&hash) else {
        return StatusCode::UNAUTHORIZED;
    };

    let fresh_auth = match oauth::ensure_fresh_token(&state, &auth.broadcaster_login).await {
        Ok(auth) => auth,
        Err(err) => {
            tracing::warn!(%err, "failed to refresh token before sending chat message");
            return StatusCode::BAD_GATEWAY;
        }
    };

    let resp = state
        .http
        .post("https://api.twitch.tv/helix/chat/messages")
        .header("Client-Id", &state.twitch_client_id)
        .header("Authorization", format!("Bearer {}", fresh_auth.access_token))
        .json(&serde_json::json!({
            "broadcaster_id": fresh_auth.broadcaster_id,
            "sender_id": fresh_auth.broadcaster_id,
            "message": req.text,
        }))
        .send()
        .await;

    match resp {
        Ok(resp) if resp.status().is_success() => StatusCode::OK,
        Ok(resp) => {
            let status = resp.status();
            let text = resp.text().await.unwrap_or_default();
            tracing::warn!(%status, %text, "twitch send chat message failed");
            StatusCode::BAD_GATEWAY
        }
        Err(err) => {
            tracing::warn!(%err, "twitch send chat message request failed");
            StatusCode::BAD_GATEWAY
        }
    }
}

#[derive(Deserialize)]
struct ItemNameQuery {
    id: u32,
}

// Proxies Jagex's catalogue API since it sends no CORS headers.
async fn item_name(
    State(state): State<Arc<AppState>>,
    Query(q): Query<ItemNameQuery>,
) -> Json<ItemNameResponse> {
    if let Some(cached) = state.item_names.get(&q.id) {
        return Json(ItemNameResponse { name: cached.clone() });
    }

    let name = fetch_item_name(&state, q.id).await;
    state.item_names.insert(q.id, name.clone());
    Json(ItemNameResponse { name })
}

async fn fetch_item_name(state: &Arc<AppState>, id: u32) -> Option<String> {
    let url = format!("https://secure.runescape.com/m=itemdb_rs/api/catalogue/detail.json?item={id}");
    let resp = state.http.get(&url).send().await.ok()?;
    if !resp.status().is_success() {
        return None;
    }
    let body: JagexCatalogueDetailResponse = resp.json().await.ok()?;
    Some(body.item.name)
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

        oauth::sweep_expired_pairings(&state);
    }
}
