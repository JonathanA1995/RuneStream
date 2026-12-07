use std::collections::VecDeque;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex as StdMutex};
use std::time::{Duration, Instant};

use dashmap::DashMap;
use tokio::sync::{Mutex, RwLock};
use tokio_util::sync::CancellationToken;

use crate::models::{
    ChannelKey, ChatBadge, ChatEmote, ChatMessage, LiveStatus, LoadoutSnapshot, TwitchEvent,
    TwitchEventKind,
};
use crate::emote_channels::VerifiedChannels;
use crate::persist::{EmoteRequestStore, TokenStore};
use crate::twitch::oauth::PairingHandle;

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

const EVENT_BUFFER_CAPACITY: usize = 200;

pub struct EventBuffer {
    next_id: AtomicU64,
    events: VecDeque<TwitchEvent>,
}

impl EventBuffer {
    pub fn new() -> Self {
        Self {
            next_id: AtomicU64::new(1),
            events: VecDeque::with_capacity(EVENT_BUFFER_CAPACITY),
        }
    }

    pub fn push(&mut self, kind: TwitchEventKind, viewer_name: Option<String>, fields: serde_json::Value) {
        let id = self.next_id.fetch_add(1, Ordering::Relaxed);
        if self.events.len() >= EVENT_BUFFER_CAPACITY {
            self.events.pop_front();
        }
        self.events.push_back(TwitchEvent {
            id,
            kind,
            timestamp: chrono::Utc::now(),
            viewer_name,
            fields,
        });
    }

    pub fn since(&self, cursor: u64) -> (Vec<TwitchEvent>, u64) {
        let events: Vec<TwitchEvent> = self
            .events
            .iter()
            .filter(|e| e.id > cursor)
            .cloned()
            .collect();
        let next_cursor = self.next_id.load(Ordering::Relaxed).saturating_sub(1);
        (events, next_cursor)
    }

    pub fn latest_cursor(&self) -> u64 {
        self.next_id.load(Ordering::Relaxed).saturating_sub(1)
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
    pub twitch_extension_secret: String,
    pub twitch_app_token: Mutex<Option<TwitchAppToken>>,
    pub token_store: Arc<TokenStore>,
    pub emote_request_store: Arc<EmoteRequestStore>,
    pub internal_job_secret: String,
    pub verified_channels_cache: Mutex<Option<(Instant, VerifiedChannels)>>,
    pub pairings: DashMap<String, PairingHandle>,

    pub loadouts: DashMap<String, LoadoutSnapshot>,
    pub event_buffers: DashMap<String, Arc<Mutex<EventBuffer>>>,
    pub eventsub_cancellations: DashMap<String, CancellationToken>,
    pub item_names: DashMap<u32, Option<String>>,

    pub extension_settings: DashMap<String, serde_json::Value>,
    pub bits_cooldowns: DashMap<String, i64>,
    pub used_bits_transactions: DashMap<String, ()>,

    /// IP -> (hour-long window start, requests so far in that window).
    pub emote_request_rate_limit: DashMap<String, (i64, u32)>,
}

impl AppState {
    pub fn new() -> anyhow::Result<Arc<Self>> {
        let token_store_path = std::env::var("TOKEN_STORE_PATH")
            .unwrap_or_else(|_| "./data/streamers.json".to_string());
        let token_store = Arc::new(TokenStore::load(token_store_path.into())?);
        let emote_request_store_path = std::env::var("EMOTE_REQUEST_STORE_PATH")
            .unwrap_or_else(|_| "./data/emote_requests.json".to_string());
        let emote_request_store = Arc::new(EmoteRequestStore::load(emote_request_store_path.into())?);
        let http = reqwest::Client::builder()
            .timeout(Duration::from_secs(15))
            .build()?;

        Ok(Arc::new(Self {
            channels: DashMap::new(),
            http,
            twitch_client_id: std::env::var("TWITCH_CLIENT_ID").unwrap_or_default(),
            twitch_client_secret: std::env::var("TWITCH_CLIENT_SECRET").unwrap_or_default(),
            youtube_api_key: std::env::var("YOUTUBE_API_KEY").unwrap_or_default(),
            twitch_extension_secret: std::env::var("TWITCH_EXTENSION_SECRET").unwrap_or_default(),
            twitch_app_token: Mutex::new(None),
            token_store,
            emote_request_store,
            internal_job_secret: std::env::var("INTERNAL_JOB_SECRET").unwrap_or_default(),
            verified_channels_cache: Mutex::new(None),
            pairings: DashMap::new(),
            event_buffers: DashMap::new(),
            eventsub_cancellations: DashMap::new(),
            loadouts: DashMap::new(),
            item_names: DashMap::new(),
            extension_settings: DashMap::new(),
            bits_cooldowns: DashMap::new(),
            used_bits_transactions: DashMap::new(),
            emote_request_rate_limit: DashMap::new(),
        }))
    }

    pub fn get_or_create_event_buffer(&self, login: &str) -> Arc<Mutex<EventBuffer>> {
        self.event_buffers
            .entry(login.to_lowercase())
            .or_insert_with(|| Arc::new(Mutex::new(EventBuffer::new())))
            .clone()
    }
}
