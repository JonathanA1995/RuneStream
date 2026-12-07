use std::sync::atomic::Ordering;
use std::sync::Arc;
use std::time::Duration;

use axum::extract::{Path, Query, State};
use axum::http::{HeaderMap, StatusCode};
use axum::response::{Html, IntoResponse, Redirect};
use axum::routing::{get, post};
use axum::{Json, Router};
use serde::{Deserialize, Serialize};
use tower_http::cors::CorsLayer;

use crate::models::{
    event_settings_with_defaults, ChannelRef, CheckRequest, CheckResponse, CheckResponseEntry,
    ChatQuery, ChatResponse, EventSettingsMap, EventsResponse, ItemNameResponse,
    JagexCatalogueDetailResponse, LoadoutSnapshot, Platform, SendChatRequest, TwitchEventKind,
};
use crate::persist::StreamerAuth;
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
        .route("/ext/broadcaster/connection", get(ext_broadcaster_connection))
        .route("/ext/broadcaster/settings", post(ext_broadcaster_settings_post))
        .route("/ext/bits/status", get(ext_bits_status))
        .route("/ext/bits/redeem", post(ext_bits_redeem))
        .route("/ext/events/inject", post(ext_events_inject))
        .route("/item-name", get(item_name))
        .route("/api/emote-channels", get(emote_channels))
        .route("/api/emote-requests", post(emote_requests_post))
        .route("/internal/emote-requests/drain", post(emote_requests_drain))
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
            tokio::spawn(twitch::irc::run_chat_reader(channel, channel_state, cancel));
        }
        Platform::Youtube => {
            tokio::spawn(youtube::run_poller(state, channel, channel_state, cancel));
        }
    }
}

fn require_plugin_auth(state: &AppState, headers: &HeaderMap) -> Result<StreamerAuth, StatusCode> {
    let token = bearer_token(headers).ok_or(StatusCode::UNAUTHORIZED)?;
    let hash = oauth::hash_token(token);
    state
        .token_store
        .get_by_plugin_token_hash(&hash)
        .ok_or(StatusCode::UNAUTHORIZED)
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
    let Some(handle) = state.pairings.get(&code).map(|entry| entry.value().clone()) else {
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
    let auth = match require_plugin_auth(&state, &headers) {
        Ok(auth) => auth,
        Err(status) => return status,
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
    let auth = match require_plugin_auth(&state, &headers) {
        Ok(auth) => auth,
        Err(status) => return status,
    };

    snapshot.updated_at = chrono::Utc::now().timestamp();
    state.loadouts.insert(auth.broadcaster_id, snapshot);
    StatusCode::OK
}

fn require_extension_jwt(
    state: &AppState,
    headers: &HeaderMap,
) -> Result<twitch::ext_jwt::ExtensionClaims, StatusCode> {
    let token = bearer_token(headers).ok_or(StatusCode::UNAUTHORIZED)?;
    if state.twitch_extension_secret.is_empty() {
        tracing::warn!("TWITCH_EXTENSION_SECRET is not configured, rejecting extension request");
        return Err(StatusCode::SERVICE_UNAVAILABLE);
    }
    twitch::ext_jwt::verify_extension_jwt(token, &state.twitch_extension_secret)
        .map_err(|_| StatusCode::UNAUTHORIZED)
}

async fn ext_loadout(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
) -> Result<Json<LoadoutSnapshot>, StatusCode> {
    let claims = require_extension_jwt(&state, &headers)?;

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
    let auth = require_plugin_auth(&state, &headers)?;

    Ok(Json(event_settings_with_defaults(&auth.event_settings)))
}

fn require_broadcaster_jwt(
    state: &AppState,
    headers: &HeaderMap,
) -> Result<twitch::ext_jwt::ExtensionClaims, StatusCode> {
    let claims = require_extension_jwt(state, headers)?;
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

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct BroadcasterConnectionResponse {
    connected: bool,
    last_seen_seconds: Option<i64>,
    character_name: Option<String>,
}

async fn ext_broadcaster_connection(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
) -> Result<Json<BroadcasterConnectionResponse>, StatusCode> {
    let claims = require_broadcaster_jwt(&state, &headers)?;

    let connected = state
        .token_store
        .get_by_broadcaster_id(&claims.channel_id)
        .is_some();
    let loadout = state.loadouts.get(&claims.channel_id);
    let last_seen_seconds = loadout
        .as_ref()
        .map(|entry| (chrono::Utc::now().timestamp() - entry.updated_at).max(0));
    let character_name = loadout.map(|entry| entry.display_name.clone());

    Ok(Json(BroadcasterConnectionResponse {
        connected,
        last_seen_seconds,
        character_name,
    }))
}

async fn ext_broadcaster_settings_post(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    Json(settings): Json<serde_json::Value>,
) -> Result<StatusCode, StatusCode> {
    let claims = require_broadcaster_jwt(&state, &headers)?;
    state.extension_settings.insert(claims.channel_id, settings);
    Ok(StatusCode::OK)
}

fn bits_cooldowns_json(state: &AppState, channel_id: &str) -> serde_json::Value {
    let now = chrono::Utc::now().timestamp();
    let rewards = state
        .extension_settings
        .get(channel_id)
        .and_then(|settings| settings.get("bits")?.get("rewards")?.as_object().cloned())
        .unwrap_or_default();

    let mut out = serde_json::Map::new();
    for (effect_id, reward) in rewards {
        let cooldown_secs = reward.get("cooldown").and_then(|v| v.as_i64()).unwrap_or(0);
        let key = format!("{channel_id}:{effect_id}");
        let last_used = state.bits_cooldowns.get(&key).map(|v| *v).unwrap_or(0);
        let remaining = (last_used + cooldown_secs - now).max(0);
        out.insert(effect_id, serde_json::json!(remaining));
    }
    serde_json::Value::Object(out)
}

#[derive(Serialize)]
struct BitsStatusResponse {
    paused: bool,
    cooldowns: serde_json::Value,
}

async fn ext_bits_status(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
) -> Result<Json<BitsStatusResponse>, StatusCode> {
    let claims = require_extension_jwt(&state, &headers)?;

    let paused = state
        .extension_settings
        .get(&claims.channel_id)
        .and_then(|settings| settings.get("bits")?.get("paused")?.as_bool())
        .unwrap_or(false);

    Ok(Json(BitsStatusResponse {
        paused,
        cooldowns: bits_cooldowns_json(&state, &claims.channel_id),
    }))
}

#[derive(Deserialize)]
struct BitsRedeemRequest {
    #[serde(rename = "transactionReceipt")]
    transaction_receipt: String,
    #[serde(default, rename = "displayName")]
    display_name: Option<String>,
}

#[derive(Serialize)]
struct BitsRedeemResponse {
    ok: bool,
    cooldowns: serde_json::Value,
}

async fn ext_bits_redeem(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    Json(body): Json<BitsRedeemRequest>,
) -> Result<Json<BitsRedeemResponse>, StatusCode> {
    let claims = require_extension_jwt(&state, &headers)?;

    let Some(auth) = state.token_store.get_by_broadcaster_id(&claims.channel_id) else {
        tracing::warn!(channel_id = %claims.channel_id, "bits redeem: no paired streamer for this channel_id");
        return Err(StatusCode::NOT_FOUND);
    };

    if state.twitch_extension_secret.is_empty() {
        tracing::warn!("bits redeem: TWITCH_EXTENSION_SECRET is not configured");
        return Err(StatusCode::SERVICE_UNAVAILABLE);
    }
    let receipt = match twitch::ext_jwt::verify_bits_receipt(&body.transaction_receipt, &state.twitch_extension_secret) {
        Ok(receipt) => receipt,
        Err(err) => {
            tracing::warn!(%err, channel_id = %claims.channel_id, "bits redeem: receipt verification failed");
            return Err(StatusCode::UNAUTHORIZED);
        }
    };

    let Some((effect_id, _price)) = receipt.product.sku.rsplit_once('_') else {
        tracing::warn!(sku = %receipt.product.sku, "bits redeem: sku has no underscore to split effect/price");
        return Err(StatusCode::BAD_REQUEST);
    };

    let cooldowns = bits_cooldowns_json(&state, &claims.channel_id);

    if state.used_bits_transactions.insert(receipt.transaction_id.clone(), ()).is_some() {
        tracing::info!(transaction_id = %receipt.transaction_id, "bits redeem: duplicate transaction, skipping");
        return Ok(Json(BitsRedeemResponse { ok: true, cooldowns }));
    }

    let settings = state.extension_settings.get(&claims.channel_id);
    let paused = settings
        .as_ref()
        .and_then(|s| s.get("bits")?.get("paused")?.as_bool())
        .unwrap_or(false);
    let reward = settings
        .as_ref()
        .and_then(|s| s.get("bits")?.get("rewards")?.get(effect_id)?.as_object().cloned());
    let enabled = reward
        .as_ref()
        .and_then(|r| r.get("on")?.as_bool())
        .unwrap_or(false);
    let cooldown_secs = reward
        .as_ref()
        .and_then(|r| r.get("cooldown")?.as_i64())
        .unwrap_or(0);
    drop(settings);

    let cooldown_key = format!("{}:{effect_id}", claims.channel_id);
    let now = chrono::Utc::now().timestamp();

    let mut triggered = false;
    if !paused && enabled {
        state
            .bits_cooldowns
            .entry(cooldown_key)
            .and_modify(|last_used| {
                if now - *last_used >= cooldown_secs {
                    *last_used = now;
                    triggered = true;
                }
            })
            .or_insert_with(|| {
                triggered = true;
                now
            });
    }

    if triggered {
        let buffer = state.get_or_create_event_buffer(&auth.broadcaster_login);
        buffer.lock().await.push(
            TwitchEventKind::BitsEffect,
            body.display_name,
            serde_json::json!({
                "effect": effect_id,
                "sku": receipt.product.sku,
                "bits": receipt.product.cost.amount,
            }),
        );
    }

    Ok(Json(BitsRedeemResponse {
        ok: true,
        cooldowns: bits_cooldowns_json(&state, &claims.channel_id),
    }))
}

#[derive(Deserialize)]
struct EventInjectRequest {
    kind: String,
    #[serde(default, rename = "viewerName")]
    viewer_name: Option<String>,
    #[serde(default)]
    fields: serde_json::Value,
}

async fn ext_events_inject(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    Json(req): Json<EventInjectRequest>,
) -> Result<StatusCode, StatusCode> {
    if std::env::var("DEV_ALLOW_EVENT_INJECT").ok().as_deref() != Some("true") {
        return Err(StatusCode::NOT_FOUND);
    }

    let claims = require_extension_jwt(&state, &headers)?;

    let Some(auth) = state.token_store.get_by_broadcaster_id(&claims.channel_id) else {
        return Err(StatusCode::NOT_FOUND);
    };

    let kind: TwitchEventKind = serde_json::from_value(serde_json::Value::String(req.kind))
        .map_err(|_| StatusCode::BAD_REQUEST)?;

    let buffer = state.get_or_create_event_buffer(&auth.broadcaster_login);
    buffer.lock().await.push(kind, req.viewer_name, req.fields);

    Ok(StatusCode::OK)
}

#[derive(Deserialize)]
struct EventsPollQuery {
    channel: String,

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
    let auth = match require_plugin_auth(&state, &headers) {
        Ok(auth) => auth,
        Err(status) => return status,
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

async fn item_name(
    State(state): State<Arc<AppState>>,
    Query(q): Query<ItemNameQuery>,
) -> Json<ItemNameResponse> {
    if let Some(cached) = state.item_names.get(&q.id) {
        return Json(ItemNameResponse { name: cached.clone() });
    }

    let name = fetch_item_name(&state, q.id).await;
    if name.is_some() {
        state.item_names.insert(q.id, name.clone());
    }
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

#[derive(Serialize)]
struct EmoteChannelEntry {
    name: String,
    platform: Platform,
    status: &'static str,
}

async fn emote_channels(
    State(state): State<Arc<AppState>>,
) -> Result<Json<Vec<EmoteChannelEntry>>, StatusCode> {
    let verified = crate::emote_channels::fetch_verified_channels(&state)
        .await
        .map_err(|err| {
            tracing::warn!(%err, "emote-channels: failed to fetch verified-channels.json");
            StatusCode::BAD_GATEWAY
        })?;

    let mut out: Vec<EmoteChannelEntry> = verified
        .twitch
        .iter()
        .map(|name| EmoteChannelEntry { name: name.clone(), platform: Platform::Twitch, status: "added" })
        .chain(
            verified
                .youtube
                .iter()
                .map(|name| EmoteChannelEntry { name: name.clone(), platform: Platform::Youtube, status: "added" }),
        )
        .collect();

    for request in state.emote_request_store.all() {
        out.push(EmoteChannelEntry { name: request.name, platform: request.platform, status: "requested" });
    }

    Ok(Json(out))
}

#[derive(Deserialize)]
struct EmoteRequestBody {
    platform: Platform,
    name: String,
}

#[derive(Serialize)]
struct EmoteRequestResponse {
    result: &'static str,
    name: String,
}

fn client_ip(headers: &HeaderMap) -> String {
    headers
        .get("CF-Connecting-IP")
        .or_else(|| headers.get("X-Forwarded-For"))
        .and_then(|v| v.to_str().ok())
        .map(|v| v.split(',').next().unwrap_or(v).trim().to_string())
        .unwrap_or_else(|| "unknown".to_string())
}

const EMOTE_REQUEST_RATE_LIMIT: u32 = 5;
const EMOTE_REQUEST_RATE_WINDOW_SECS: i64 = 3600;

fn rate_limited(state: &AppState, ip: &str) -> bool {
    let now = chrono::Utc::now().timestamp();
    let mut entry = state
        .emote_request_rate_limit
        .entry(ip.to_string())
        .or_insert((now, 0));
    let (window_start, count) = *entry;
    if now - window_start >= EMOTE_REQUEST_RATE_WINDOW_SECS {
        *entry = (now, 1);
        return false;
    }
    if count >= EMOTE_REQUEST_RATE_LIMIT {
        return true;
    }
    entry.1 = count + 1;
    false
}

async fn emote_requests_post(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    Json(body): Json<EmoteRequestBody>,
) -> Json<EmoteRequestResponse> {
    let name = crate::emote_channels::normalize(body.platform, &body.name);

    if name.trim_start_matches('@').is_empty() || name.len() > crate::emote_channels::MAX_NAME_LEN {
        return Json(EmoteRequestResponse { result: "not_found", name: body.name });
    }

    if rate_limited(&state, &client_ip(&headers)) {
        return Json(EmoteRequestResponse { result: "rate_limited", name });
    }

    let verified = match crate::emote_channels::fetch_verified_channels(&state).await {
        Ok(v) => v,
        Err(err) => {
            tracing::warn!(%err, "emote-requests: failed to fetch verified-channels.json");
            return Json(EmoteRequestResponse { result: "not_found", name });
        }
    };
    if verified.contains(body.platform, &name) {
        return Json(EmoteRequestResponse { result: "already_added", name });
    }

    let key = format!("{}:{}", body.platform, name);
    if state.emote_request_store.contains(&key) {
        return Json(EmoteRequestResponse { result: "already_requested", name });
    }

    let exists = match body.platform {
        Platform::Twitch => twitch::helix::user_exists(&state, &name).await,
        Platform::Youtube => youtube::resolve_channel_id(&state, &name).await.map(|_| true),
    };
    match exists {
        Ok(true) => {}
        Ok(false) => return Json(EmoteRequestResponse { result: "not_found", name }),
        Err(err) => {
            tracing::warn!(%err, platform = %body.platform, %name, "emote-requests: existence check failed");
            return Json(EmoteRequestResponse { result: "not_found", name });
        }
    }

    let request = crate::persist::EmoteRequest {
        platform: body.platform,
        name: name.clone(),
        requested_at: chrono::Utc::now().timestamp(),
    };
    let inserted = state.emote_request_store.insert_if_absent(key, request).unwrap_or(false);
    let result = if inserted { "requested" } else { "already_requested" };
    Json(EmoteRequestResponse { result, name })
}

/// Called weekly by the "Open emote request PR" GitHub Actions workflow, not by the website.
/// Draining (read + clear in one step) means a request can never be left stranded in the
/// store after its batch has already been turned into a PR.
async fn emote_requests_drain(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
) -> Result<Json<Vec<crate::persist::EmoteRequest>>, StatusCode> {
    let provided = headers
        .get("X-Internal-Secret")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("");
    if state.internal_job_secret.is_empty() || provided != state.internal_job_secret {
        return Err(StatusCode::UNAUTHORIZED);
    }

    state
        .emote_request_store
        .drain()
        .map(Json)
        .map_err(|err| {
            tracing::error!(%err, "emote-requests drain failed");
            StatusCode::INTERNAL_SERVER_ERROR
        })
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
