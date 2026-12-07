use std::sync::Arc;
use std::time::Duration;

use serde::Deserialize;
use tokio_util::sync::CancellationToken;

use crate::models::LiveStatus;
use crate::state::{AppState, ChannelState};

const SEARCH_INTERVAL: Duration = Duration::from_secs(5 * 60);

#[derive(Deserialize)]
struct SearchResponse {
    items: Vec<SearchItem>,
}

#[derive(Deserialize)]
struct SearchItem {
    id: SearchItemId,
}

#[derive(Deserialize)]
struct SearchItemId {
    #[serde(rename = "videoId")]
    video_id: Option<String>,
}

#[derive(Deserialize)]
struct ChannelsResponse {
    items: Vec<ChannelItem>,
}

#[derive(Deserialize)]
struct ChannelItem {
    id: String,
}

pub(crate) async fn resolve_channel_id(state: &AppState, channel: &str) -> anyhow::Result<String> {
    if !channel.starts_with('@') {
        return Ok(channel.to_string());
    }

    let resp: ChannelsResponse = state
        .http
        .get("https://www.googleapis.com/youtube/v3/channels")
        .query(&[
            ("part", "id"),
            ("forHandle", channel),
            ("key", state.youtube_api_key.as_str()),
        ])
        .send()
        .await?
        .error_for_status()?
        .json()
        .await?;

    resp.items
        .into_iter()
        .next()
        .map(|item| item.id)
        .ok_or_else(|| anyhow::anyhow!("no channel found for handle {channel}"))
}

#[derive(Deserialize)]
struct VideosResponse {
    items: Vec<VideoItem>,
}

#[derive(Deserialize)]
struct VideoItem {
    snippet: Snippet,
    #[serde(rename = "liveStreamingDetails")]
    live_streaming_details: Option<LiveStreamingDetails>,
}

#[derive(Deserialize)]
struct Snippet {
    title: String,
}

#[derive(Deserialize)]
struct LiveStreamingDetails {
    #[serde(rename = "activeLiveChatId")]
    active_live_chat_id: Option<String>,
    #[serde(rename = "concurrentViewers")]
    concurrent_viewers: Option<String>,
}

#[derive(Deserialize)]
struct LiveChatMessagesResponse {
    items: Vec<LiveChatMessageItem>,
    #[serde(rename = "nextPageToken")]
    next_page_token: Option<String>,
    #[serde(rename = "pollingIntervalMillis")]
    polling_interval_millis: u64,
}

#[derive(Deserialize)]
struct LiveChatMessageItem {
    #[serde(rename = "authorDetails")]
    author_details: AuthorDetails,
    snippet: MessageSnippet,
}

#[derive(Deserialize)]
struct AuthorDetails {
    #[serde(rename = "displayName")]
    display_name: String,
}

#[derive(Deserialize)]
struct MessageSnippet {
    #[serde(rename = "displayMessage")]
    display_message: Option<String>,
}

async fn find_live_video_id(state: &AppState, channel_id: &str) -> anyhow::Result<Option<String>> {
    let resp: SearchResponse = state
        .http
        .get("https://www.googleapis.com/youtube/v3/search")
        .query(&[
            ("part", "id"),
            ("channelId", channel_id),
            ("eventType", "live"),
            ("type", "video"),
            ("key", state.youtube_api_key.as_str()),
        ])
        .send()
        .await?
        .error_for_status()?
        .json()
        .await?;

    Ok(resp.items.into_iter().next().and_then(|i| i.id.video_id))
}

async fn fetch_video_details(
    state: &AppState,
    video_id: &str,
) -> anyhow::Result<(LiveStatus, Option<String>)> {
    let resp: VideosResponse = state
        .http
        .get("https://www.googleapis.com/youtube/v3/videos")
        .query(&[
            ("part", "snippet,liveStreamingDetails"),
            ("id", video_id),
            ("key", state.youtube_api_key.as_str()),
        ])
        .send()
        .await?
        .error_for_status()?
        .json()
        .await?;

    let Some(video) = resp.items.into_iter().next() else {
        return Ok((LiveStatus::default(), None));
    };

    let details = video.live_streaming_details;
    let viewer_count = details
        .as_ref()
        .and_then(|d| d.concurrent_viewers.as_ref())
        .and_then(|v| v.parse::<u64>().ok());
    let live_chat_id = details.and_then(|d| d.active_live_chat_id);

    let status = LiveStatus {
        is_live: true,
        title: Some(video.snippet.title),
        viewer_count,
        started_at: None,
    };
    Ok((status, live_chat_id))
}

async fn poll_chat_page(
    state: &AppState,
    live_chat_id: &str,
    page_token: Option<&str>,
    channel_state: &ChannelState,
) -> anyhow::Result<(Option<String>, u64)> {
    let mut query = vec![
        ("liveChatId", live_chat_id),
        ("part", "snippet,authorDetails"),
        ("key", state.youtube_api_key.as_str()),
    ];
    if let Some(token) = page_token {
        query.push(("pageToken", token));
    }

    let resp: LiveChatMessagesResponse = state
        .http
        .get("https://www.googleapis.com/youtube/v3/liveChat/messages")
        .query(&query)
        .send()
        .await?
        .error_for_status()?
        .json()
        .await?;

    let mut chat = channel_state.chat.lock().await;
    for item in resp.items {
        if let Some(text) = item.snippet.display_message {
            chat.push(
                item.author_details.display_name,
                text,
                None,
                Vec::new(),
                Vec::new(),
            );
        }
    }
    drop(chat);

    Ok((resp.next_page_token, resp.polling_interval_millis))
}

const IDLE_CHECK_INTERVAL: Duration = Duration::from_secs(5);

pub async fn run_poller(
    state: Arc<AppState>,
    channel_id: String,
    channel_state: Arc<ChannelState>,
    cancel: CancellationToken,
) {
    let mut resolved_id: Option<String> = None;

    loop {
        if cancel.is_cancelled() {
            return;
        }

        if !channel_state.wants_anything() {
            if sleep_or_cancel(IDLE_CHECK_INTERVAL, &cancel).await {
                return;
            }
            continue;
        }

        if resolved_id.is_none() {
            match resolve_channel_id(&state, &channel_id).await {
                Ok(id) => resolved_id = Some(id),
                Err(err) => {
                    tracing::warn!(%channel_id, %err, "youtube handle resolution failed");
                    if sleep_or_cancel(SEARCH_INTERVAL, &cancel).await {
                        return;
                    }
                    continue;
                }
            }
        }
        let resolved_id = resolved_id.as_deref().unwrap();

        let video_id = match find_live_video_id(&state, resolved_id).await {
            Ok(Some(id)) => id,
            Ok(None) => {
                *channel_state.live.write().await = LiveStatus::default();
                *channel_state.youtube_live_chat_id.write().await = None;
                if sleep_or_cancel(SEARCH_INTERVAL, &cancel).await {
                    return;
                }
                continue;
            }
            Err(err) => {
                tracing::warn!(%channel_id, %err, "youtube search.list failed");
                if sleep_or_cancel(SEARCH_INTERVAL, &cancel).await {
                    return;
                }
                continue;
            }
        };

        let (status, live_chat_id) = match fetch_video_details(&state, &video_id).await {
            Ok(result) => result,
            Err(err) => {
                tracing::warn!(%channel_id, %err, "youtube videos.list failed");
                if sleep_or_cancel(SEARCH_INTERVAL, &cancel).await {
                    return;
                }
                continue;
            }
        };
        *channel_state.live.write().await = status;
        *channel_state.youtube_live_chat_id.write().await = live_chat_id.clone();

        let Some(live_chat_id) = live_chat_id else {
            if sleep_or_cancel(SEARCH_INTERVAL, &cancel).await {
                return;
            }
            continue;
        };

        if !channel_state.wants_chat() {
            if sleep_or_cancel(SEARCH_INTERVAL, &cancel).await {
                return;
            }
            continue;
        }

        let mut page_token: Option<String> = None;
        loop {
            if !channel_state.wants_chat() {
                break;
            }
            match poll_chat_page(&state, &live_chat_id, page_token.as_deref(), &channel_state).await {
                Ok((next_token, interval_ms)) => {
                    page_token = next_token;
                    if page_token.is_none() {
                        break;
                    }
                    if sleep_or_cancel(Duration::from_millis(interval_ms), &cancel).await {
                        return;
                    }
                }
                Err(err) => {
                    tracing::warn!(%channel_id, %err, "youtube liveChatMessages.list failed");
                    break;
                }
            }
        }
    }
}

async fn sleep_or_cancel(dur: Duration, cancel: &CancellationToken) -> bool {
    tokio::select! {
        _ = tokio::time::sleep(dur) => false,
        _ = cancel.cancelled() => true,
    }
}
