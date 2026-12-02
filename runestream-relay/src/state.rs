use std::collections::VecDeque;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex as StdMutex};
use std::time::{Duration, Instant};

use dashmap::DashMap;
use tokio::sync::{Mutex, RwLock};
use tokio_util::sync::CancellationToken;

use crate::models::{ChannelKey, ChatBadge, ChatEmote, ChatMessage, LiveStatus};

const CHAT_BUFFER_CAPACITY: usize = 500;

pub const LIVE_TTL: Duration = Duration::from_secs(15);
pub const CHAT_TTL: Duration = Duration::from_secs(10);

pub struct ChatBuffer {
    next_id: AtomicU64,
    messages: VecDeque<ChatMessage>,
}

impl ChatBuffer {
    fn new() -> Self {
        Self {
            next_id: AtomicU64::new(1),
            messages: VecDeque::with_capacity(CHAT_BUFFER_CAPACITY),
        }
    }

    pub fn push(
        &mut self,
        author: String,
        text: String,
        colour: Option<String>,
        badges: Vec<ChatBadge>,
        emotes: Vec<ChatEmote>,
    ) {
        let id = self.next_id.fetch_add(1, Ordering::Relaxed);
        if self.messages.len() >= CHAT_BUFFER_CAPACITY {
            self.messages.pop_front();
        }
        self.messages.push_back(ChatMessage {
            id,
            author,
            text,
            timestamp: chrono::Utc::now(),
            colour,
            badges,
            emotes,
        });
    }

    pub fn since(&self, cursor: u64) -> (Vec<ChatMessage>, u64) {
        let messages: Vec<ChatMessage> = self
            .messages
            .iter()
            .filter(|m| m.id > cursor)
            .cloned()
            .collect();
        let next_cursor = self.next_id.load(Ordering::Relaxed).saturating_sub(1);
        (messages, next_cursor)
    }
}

pub struct ChannelState {
    live_last_seen: StdMutex<Option<Instant>>,
    chat_last_seen: StdMutex<Option<Instant>>,
    pub live: RwLock<LiveStatus>,
    pub chat: Mutex<ChatBuffer>,
    pub youtube_live_chat_id: RwLock<Option<String>>,
    pub cancel: CancellationToken,
    pub started: std::sync::atomic::AtomicBool,
}

impl ChannelState {
    pub fn new() -> Self {
        Self {
            live_last_seen: StdMutex::new(None),
            chat_last_seen: StdMutex::new(None),
            live: RwLock::new(LiveStatus::default()),
            chat: Mutex::new(ChatBuffer::new()),
            youtube_live_chat_id: RwLock::new(None),
            cancel: CancellationToken::new(),
            started: std::sync::atomic::AtomicBool::new(false),
        }
    }

    pub fn touch_live(&self) {
        *self.live_last_seen.lock().unwrap() = Some(Instant::now());
    }

    pub fn touch_chat(&self) {
        *self.chat_last_seen.lock().unwrap() = Some(Instant::now());
    }

    fn fresh(last_seen: &StdMutex<Option<Instant>>, ttl: Duration) -> bool {
        match *last_seen.lock().unwrap() {
            Some(instant) => instant.elapsed() < ttl,
            None => false,
        }
    }

    pub fn wants_live(&self) -> bool {
        Self::fresh(&self.live_last_seen, LIVE_TTL)
    }

    pub fn wants_chat(&self) -> bool {
        Self::fresh(&self.chat_last_seen, CHAT_TTL)
    }

    pub fn wants_anything(&self) -> bool {
        self.wants_live() || self.wants_chat()
    }
}

pub struct TwitchAppToken {
    pub token: String,
    pub expires_at: Instant,
}

pub struct AppState {
    pub channels: DashMap<ChannelKey, Arc<ChannelState>>,
    pub http: reqwest::Client,
    pub twitch_client_id: String,
    pub twitch_client_secret: String,
    pub youtube_api_key: String,
    pub twitch_app_token: Mutex<Option<TwitchAppToken>>,
}

impl AppState {
    pub fn new() -> Arc<Self> {
        Arc::new(Self {
            channels: DashMap::new(),
            http: reqwest::Client::new(),
            twitch_client_id: std::env::var("TWITCH_CLIENT_ID").unwrap_or_default(),
            twitch_client_secret: std::env::var("TWITCH_CLIENT_SECRET").unwrap_or_default(),
            youtube_api_key: std::env::var("YOUTUBE_API_KEY").unwrap_or_default(),
            twitch_app_token: Mutex::new(None),
        })
    }
}
