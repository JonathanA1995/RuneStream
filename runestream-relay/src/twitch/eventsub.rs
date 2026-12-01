use std::sync::Arc;
use std::time::Duration;

use futures_util::StreamExt;
use serde::Deserialize;
use serde_json::Value;
use tokio_tungstenite::tungstenite::Message;
use tokio_util::sync::CancellationToken;

use crate::models::TwitchEventKind;
use crate::state::AppState;
use crate::twitch::oauth;

const EVENTSUB_WS_URL: &str = "wss://eventsub.wss.twitch.tv/ws";
const RETRY_DELAY: Duration = Duration::from_secs(5);

const SUBSCRIPTION_TYPES: &[(&str, &str)] = &[
    ("channel.follow", "2"),
    ("channel.subscribe", "1"),
    ("channel.subscription.message", "1"),
    ("channel.subscription.gift", "1"),
    ("channel.raid", "1"),
    ("channel.channel_points_custom_reward_redemption.add", "1"),
    ("channel.moderator.add", "1"),
    ("channel.moderator.remove", "1"),
    ("channel.hype_train.begin", "2"),
    ("channel.hype_train.progress", "2"),
    ("channel.hype_train.end", "2"),
    ("channel.charity_campaign.donate", "1"),
    ("channel.charity_campaign.start", "1"),
    ("channel.charity_campaign.progress", "1"),
    ("channel.charity_campaign.stop", "1"),
];

fn condition_for(event_type: &str, broadcaster_id: &str) -> Value {
    match event_type {
        "channel.follow" => serde_json::json!({
            "broadcaster_user_id": broadcaster_id,
            "moderator_user_id": broadcaster_id,
        }),
        "channel.raid" => serde_json::json!({ "to_broadcaster_user_id": broadcaster_id }),
        _ => serde_json::json!({ "broadcaster_user_id": broadcaster_id }),
    }
}

fn kind_for(event_type: &str) -> Option<TwitchEventKind> {
    Some(match event_type {
        "channel.follow" => TwitchEventKind::Follow,
        "channel.subscribe" => TwitchEventKind::Subscribe,
        "channel.subscription.message" => TwitchEventKind::Resub,
        "channel.subscription.gift" => TwitchEventKind::GiftSub,
        "channel.raid" => TwitchEventKind::Raid,
        "channel.channel_points_custom_reward_redemption.add" => TwitchEventKind::ChannelPointRedeem,
        "channel.moderator.add" => TwitchEventKind::ModAdded,
        "channel.moderator.remove" => TwitchEventKind::ModRemoved,
        "channel.hype_train.begin" => TwitchEventKind::HypeTrainBegin,
        "channel.hype_train.progress" => TwitchEventKind::HypeTrainProgress,
        "channel.hype_train.end" => TwitchEventKind::HypeTrainEnd,
        "channel.charity_campaign.donate" => TwitchEventKind::CharityDonate,
        "channel.charity_campaign.start" => TwitchEventKind::CharityStart,
        "channel.charity_campaign.progress" => TwitchEventKind::CharityProgress,
        "channel.charity_campaign.stop" => TwitchEventKind::CharityStop,
        _ => return None,
    })
}

fn viewer_name_for(event_type: &str, event: &Value) -> Option<String> {
    let key = if event_type == "channel.raid" {
        "from_broadcaster_user_name"
    } else {
        "user_name"
    };
    event.get(key).and_then(|v| v.as_str()).map(String::from)
}

#[derive(Deserialize)]
struct EventSubMessage {
    metadata: EventSubMetadata,
    #[serde(default)]
    payload: EventSubPayload,
}

#[derive(Deserialize)]
struct EventSubMetadata {
    message_type: String,
}

#[derive(Deserialize, Default)]
struct EventSubPayload {
    session: Option<EventSubSession>,
    subscription: Option<EventSubSubscription>,
    event: Option<Value>,
}

#[derive(Deserialize)]
struct EventSubSession {
    id: Option<String>,
}

#[derive(Deserialize)]
struct EventSubSubscription {
    #[serde(rename = "type")]
    sub_type: String,
}

async fn sleep_or_cancel(dur: Duration, cancel: &CancellationToken) -> bool {
    tokio::select! {
        _ = tokio::time::sleep(dur) => false,
        _ = cancel.cancelled() => true,
    }
}

pub async fn start_for_streamer(state: Arc<AppState>, login: String) {
    let cancel = CancellationToken::new();
    state.eventsub_cancellations.insert(login.clone(), cancel.clone());

    loop {
        if cancel.is_cancelled() || state.token_store.get(&login).is_none() {
            state.eventsub_cancellations.remove(&login);
            return;
        }

        let result = tokio::select! {
            result = run_connection(&state, &login) => result,
            _ = cancel.cancelled() => {
                state.eventsub_cancellations.remove(&login);
                return;
            }
        };

        if let Err(err) = result {
            tracing::warn!(%login, %err, "eventsub connection dropped, retrying");
        }

        if sleep_or_cancel(RETRY_DELAY, &cancel).await {
            state.eventsub_cancellations.remove(&login);
            return;
        }
    }
}

async fn run_connection(state: &Arc<AppState>, login: &str) -> anyhow::Result<()> {
    let (ws_stream, _) = tokio_tungstenite::connect_async(EVENTSUB_WS_URL).await?;
    let mut read = ws_stream;

    let session_id = loop {
        let msg = read
            .next()
            .await
            .ok_or_else(|| anyhow::anyhow!("eventsub socket closed before welcome"))??;
        let Message::Text(text) = msg else { continue };
        let parsed: EventSubMessage = serde_json::from_str(&text)?;
        if parsed.metadata.message_type == "session_welcome" {
            break parsed
                .payload
                .session
                .and_then(|s| s.id)
                .ok_or_else(|| anyhow::anyhow!("welcome message missing session id"))?;
        }
    };

    tracing::info!(%login, %session_id, "eventsub session established");
    subscribe_all(state, login, &session_id).await?;
    tracing::info!(%login, "eventsub subscriptions requested");

    loop {
        let msg = match read.next().await {
            Some(Ok(msg)) => msg,
            Some(Err(err)) => return Err(err.into()),
            None => return Err(anyhow::anyhow!("eventsub socket closed")),
        };

        let text = match msg {
            Message::Text(text) => text,
            Message::Close(_) => return Err(anyhow::anyhow!("eventsub closed by server")),
            _ => continue,
        };

        let Ok(parsed) = serde_json::from_str::<EventSubMessage>(&text) else {
            continue;
        };

        match parsed.metadata.message_type.as_str() {
            "notification" => handle_notification(state, login, parsed.payload).await,
            "session_reconnect" => {
                return Ok(());
            }
            "revocation" => {
                if let Some(sub) = parsed.payload.subscription {
                    tracing::warn!(%login, sub_type = %sub.sub_type, "an eventsub subscription was revoked");
                }
            }
            _ => {}
        }
    }
}

async fn handle_notification(state: &Arc<AppState>, login: &str, payload: EventSubPayload) {
    let (Some(subscription), Some(event)) = (payload.subscription, payload.event) else {
        return;
    };
    let Some(kind) = kind_for(&subscription.sub_type) else {
        return;
    };
    let viewer_name = viewer_name_for(&subscription.sub_type, &event);

    let buffer = state.get_or_create_event_buffer(login);
    buffer.lock().await.push(kind, viewer_name, event);
}

async fn subscribe_all(state: &Arc<AppState>, login: &str, session_id: &str) -> anyhow::Result<()> {
    let auth = oauth::ensure_fresh_token(state, login).await?;

    for (event_type, version) in SUBSCRIPTION_TYPES {
        let body = serde_json::json!({
            "type": event_type,
            "version": version,
            "condition": condition_for(event_type, &auth.broadcaster_id),
            "transport": { "method": "websocket", "session_id": session_id },
        });

        let resp = state
            .http
            .post("https://api.twitch.tv/helix/eventsub/subscriptions")
            .header("Client-Id", &state.twitch_client_id)
            .header("Authorization", format!("Bearer {}", auth.access_token))
            .json(&body)
            .send()
            .await?;

        if resp.status().is_success() {
            tracing::info!(%login, %event_type, "eventsub subscription created");
        } else {
            let status = resp.status();
            let text = resp.text().await.unwrap_or_default();
            tracing::warn!(%login, %event_type, %status, %text, "eventsub subscription request failed");
        }
    }

    Ok(())
}
