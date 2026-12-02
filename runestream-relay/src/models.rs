use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Platform {
    Twitch,
    Youtube,
}

impl std::fmt::Display for Platform {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Platform::Twitch => write!(f, "twitch"),
            Platform::Youtube => write!(f, "youtube"),
        }
    }
}

impl Platform {
    pub fn normalize_channel(&self, channel: &str) -> String {
        match self {
            Platform::Twitch => channel.to_lowercase(),
            Platform::Youtube => channel.to_string(),
        }
    }
}

impl std::str::FromStr for Platform {
    type Err = anyhow::Error;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        match s {
            "twitch" => Ok(Platform::Twitch),
            "youtube" => Ok(Platform::Youtube),
            other => Err(anyhow::anyhow!("unknown platform: {other}")),
        }
    }
}

pub type ChannelKey = (Platform, String);

#[derive(Debug, Clone, Default, Serialize)]
pub struct LiveStatus {
    pub is_live: bool,
    pub title: Option<String>,
    pub viewer_count: Option<u64>,
    pub started_at: Option<chrono::DateTime<chrono::Utc>>,
}

#[derive(Debug, Clone, Serialize)]
pub struct ChatMessage {
    pub id: u64,
    pub author: String,
    pub text: String,
    pub timestamp: chrono::DateTime<chrono::Utc>,
    pub colour: Option<String>,
    pub badges: Vec<ChatBadge>,
    pub emotes: Vec<ChatEmote>,
}

#[derive(Debug, Clone, Serialize)]
pub struct ChatBadge {
    pub set_id: String,
    pub id: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct ChatEmote {
    pub id: String,
    pub start: usize,
    pub end: usize,
}

#[derive(Debug, Deserialize)]
pub struct ChannelRef {
    pub platform: Platform,
    pub channel: String,
}

#[derive(Debug, Deserialize)]
pub struct CheckRequest {
    pub channels: Vec<ChannelRef>,
}

#[derive(Debug, Serialize)]
pub struct CheckResponseEntry {
    pub platform: Platform,
    pub channel: String,
    #[serde(flatten)]
    pub live: LiveStatus,
}

#[derive(Debug, Serialize)]
pub struct CheckResponse {
    pub channels: Vec<CheckResponseEntry>,
}

#[derive(Debug, Deserialize)]
pub struct ChatQuery {
    pub platform: Platform,
    pub channel: String,
    #[serde(default)]
    pub since: u64,
}

#[derive(Debug, Serialize)]
pub struct ChatResponse {
    pub messages: Vec<ChatMessage>,
    pub next_cursor: u64,
}
