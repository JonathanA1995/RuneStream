use std::collections::HashMap;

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

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct ItemStack {
    pub slot: u32,
    pub item_id: i64,
    pub count: i64,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct SkillEntry {
    pub skill_id: u32,
    pub level: i64,
    pub xp: f64,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct QuestEntry {
    pub quest_id: String,
    pub started: bool,
    pub finished: bool,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct LoadoutSnapshot {
    pub display_name: String,
    pub weight_kg: f64,
    #[serde(default)]
    pub money_pouch: i64,
    pub inventory: Vec<ItemStack>,
    pub equipment: Vec<ItemStack>,
    pub skills: Vec<SkillEntry>,
    #[serde(default)]
    pub combat_level: i64,
    #[serde(default)]
    pub quest_points: i64,
    pub quests: Vec<QuestEntry>,
    #[serde(default)]
    pub quests_total: i64,
    pub updated_at: i64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TwitchEventKind {
    Follow,
    Subscribe,
    Resub,
    GiftSub,
    Raid,
    ChannelPointRedeem,
    ModAdded,
    ModRemoved,
    HypeTrainBegin,
    HypeTrainProgress,
    HypeTrainEnd,
    CharityDonate,
    CharityStart,
    CharityProgress,
    CharityStop,
    BitsEffect,
}

#[derive(Debug, Clone, Serialize)]
pub struct TwitchEvent {
    pub id: u64,
    pub kind: TwitchEventKind,
    pub timestamp: chrono::DateTime<chrono::Utc>,
    pub viewer_name: Option<String>,
    pub fields: serde_json::Value,
}

#[derive(Debug, Serialize)]
pub struct EventsResponse {
    pub events: Vec<TwitchEvent>,
    pub next_cursor: u64,
}

#[derive(Debug, Deserialize)]
pub struct SendChatRequest {
    pub text: String,
}

#[derive(Debug, Deserialize)]
pub struct JagexCatalogueDetailResponse {
    pub item: JagexCatalogueItem,
}

#[derive(Debug, Deserialize)]
pub struct JagexCatalogueItem {
    pub name: String,
}

#[derive(Debug, Serialize)]
pub struct ItemNameResponse {
    pub name: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct EventTypeSettings {
    pub enabled: bool,
    pub toast: bool,
    pub chatbox: bool,
    pub overhead: bool,
    pub twitch_chat: bool,
    pub template: String,
}

pub type EventSettingsMap = HashMap<String, EventTypeSettings>;

const EVENT_DEFAULTS: &[(&str, bool, &str)] = &[
    ("follow", true, "{viewerName} just followed!"),
    ("subscribe", true, "{viewerName} just subscribed!"),
    ("resub", true, "{viewerName} resubscribed for {fields.cumulative_months} months!"),
    ("gift_sub", true, "{viewerName} gifted {fields.total} subs!"),
    ("raid", true, "{viewerName} raided with {fields.viewers} viewers!"),
    ("channel_point_redeem", true, "{viewerName} redeemed {fields.reward.title}!"),
    ("mod_added", true, "{viewerName} is now a mod!"),
    ("mod_removed", true, "{viewerName} is no longer a mod."),
    ("hype_train_begin", true, "A Hype Train has started!"),
    ("hype_train_progress", false, "Hype Train reached level {fields.level}!"),
    ("hype_train_end", true, "The Hype Train ended at level {fields.level}!"),
    ("charity_donate", true, "{viewerName} donated {fields.amount.value} to charity!"),
    ("charity_start", true, "A charity campaign has started!"),
    ("charity_progress", false, "Charity campaign progress update!"),
    ("charity_stop", true, "The charity campaign has ended!"),
];

pub fn default_event_settings() -> EventSettingsMap {
    EVENT_DEFAULTS
        .iter()
        .map(|(kind, enabled, template)| {
            (
                kind.to_string(),
                EventTypeSettings {
                    enabled: *enabled,
                    toast: false,
                    chatbox: true,
                    overhead: true,
                    twitch_chat: false,
                    template: template.to_string(),
                },
            )
        })
        .collect()
}

pub fn event_settings_with_defaults(stored: &EventSettingsMap) -> EventSettingsMap {
    let mut merged = default_event_settings();
    for (kind, settings) in stored {
        if merged.contains_key(kind) {
            merged.insert(kind.clone(), settings.clone());
        }
    }
    merged
}
