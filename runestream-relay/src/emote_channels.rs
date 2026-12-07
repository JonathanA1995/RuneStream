use std::time::{Duration, Instant};

use serde::Deserialize;

use crate::models::Platform;
use crate::state::AppState;

const VERIFIED_CHANNELS_URL: &str =
    "https://raw.githubusercontent.com/JonathanA1995/RuneStream/master/verified-channels.json";
const CACHE_TTL: Duration = Duration::from_secs(10 * 60);
pub const MAX_NAME_LEN: usize = 60;

#[derive(Debug, Clone, Default, Deserialize)]
pub struct VerifiedChannels {
    #[serde(default)]
    pub twitch: Vec<String>,
    #[serde(default)]
    pub youtube: Vec<String>,
}

impl VerifiedChannels {
    pub fn contains(&self, platform: Platform, normalized_name: &str) -> bool {
        let list = match platform {
            Platform::Twitch => &self.twitch,
            Platform::Youtube => &self.youtube,
        };
        list.iter().any(|c| normalize(platform, c) == normalized_name)
    }
}

pub async fn fetch_verified_channels(state: &AppState) -> anyhow::Result<VerifiedChannels> {
    {
        let guard = state.verified_channels_cache.lock().await;
        if let Some((fetched_at, channels)) = guard.as_ref() {
            if fetched_at.elapsed() < CACHE_TTL {
                return Ok(channels.clone());
            }
        }
    }

    let channels: VerifiedChannels = state
        .http
        .get(VERIFIED_CHANNELS_URL)
        .send()
        .await?
        .error_for_status()?
        .json()
        .await?;

    *state.verified_channels_cache.lock().await = Some((Instant::now(), channels.clone()));
    Ok(channels)
}

/// Twitch logins are lowercased, no `@`. YouTube handles are lowercased, always `@`-prefixed.
/// Must match the website's own `normalise()` in js/site.js and the `casefold()` comparison in
/// extras/icon-generator/scripts/validate_verified_channels.py.
pub fn normalize(platform: Platform, name: &str) -> String {
    let trimmed = name.trim().to_lowercase();
    match platform {
        Platform::Twitch => trimmed.trim_start_matches('@').to_string(),
        Platform::Youtube => {
            if trimmed.starts_with('@') {
                trimmed
            } else {
                format!("@{trimmed}")
            }
        }
    }
}
