use std::sync::{Arc, RwLock};
use std::time::{Duration, Instant};

use rand::RngExt;
use serde::Deserialize;
use sha2::{Digest, Sha256};

use crate::persist::StreamerAuth;
use crate::state::AppState;

pub const PAIRING_TTL: Duration = Duration::from_secs(10 * 60);
pub const PAIRING_POLL_INTERVAL_SECS: u64 = 3;

const SCOPES: &[&str] = &[
    "moderator:read:followers",
    "channel:read:subscriptions",
    "channel:read:redemptions",
    "channel:read:hype_train",
    "channel:read:charity",
    "moderation:read",
    "user:write:chat",
];

#[derive(Clone)]
pub enum PairingStatus {
    Pending,
    Completed {
        broadcaster_login: String,
        plugin_token: String,
    },
    Expired,
    Error(String),
}

pub struct PairingState {
    pub created_at: Instant,
    pub status: PairingStatus,
}

pub type PairingHandle = Arc<RwLock<PairingState>>;

fn code_alphabet() -> &'static [u8] {
    b"ABCDEFGHJKMNPQRSTUVWXYZ23456789"
}

pub fn generate_code(len: usize) -> String {
    let alphabet = code_alphabet();
    let mut rng = rand::rng();
    (0..len)
        .map(|_| alphabet[rng.random_range(0..alphabet.len())] as char)
        .collect()
}

pub fn generate_plugin_token() -> String {
    let mut rng = rand::rng();
    (0..32)
        .map(|_| format!("{:02x}", rng.random_range(0..=255u32) as u8))
        .collect()
}

pub fn hash_token(token: &str) -> String {
    let mut hasher = Sha256::new();
    hasher.update(token.as_bytes());
    format!("{:x}", hasher.finalize())
}

pub fn relay_base_url() -> String {
    std::env::var("RELAY_PUBLIC_BASE_URL").unwrap_or_else(|_| "http://localhost:8080".to_string())
}

// Twitch requires redirect_uri to be https even for localhost; the plugin's
// sandboxed HTTPRequest can't validate a self-signed cert, so only this one
// callback runs on its own https listener while everything else stays http.
pub fn oauth_callback_base_url() -> String {
    std::env::var("OAUTH_CALLBACK_BASE_URL")
        .unwrap_or_else(|_| "https://localhost:8443".to_string())
}

pub fn start_pairing(state: &AppState) -> String {
    let code = loop {
        let candidate = generate_code(8);
        if !state.pairings.contains_key(&candidate) {
            break candidate;
        }
    };
    state.pairings.insert(
        code.clone(),
        Arc::new(RwLock::new(PairingState {
            created_at: Instant::now(),
            status: PairingStatus::Pending,
        })),
    );
    code
}

pub fn sweep_expired_pairings(state: &AppState) {
    let expired: Vec<String> = state
        .pairings
        .iter()
        .filter(|entry| {
            let guard = entry.value().read().unwrap();
            matches!(guard.status, PairingStatus::Pending) && guard.created_at.elapsed() > PAIRING_TTL
        })
        .map(|entry| entry.key().clone())
        .collect();

    for code in expired {
        if let Some(handle) = state.pairings.get(&code) {
            handle.write().unwrap().status = PairingStatus::Expired;
        }
    }

    state.pairings.retain(|_, handle| {
        let guard = handle.read().unwrap();
        guard.created_at.elapsed() < PAIRING_TTL * 2
    });
}

fn urlencode(value: &str) -> String {
    let mut out = String::with_capacity(value.len());
    for b in value.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(b as char);
            }
            _ => out.push_str(&format!("%{:02X}", b)),
        }
    }
    out
}

pub fn build_authorize_url(state: &AppState, code: &str) -> String {
    let redirect_uri = format!("{}/pair/callback", oauth_callback_base_url());
    let scope = SCOPES.join(" ");
    format!(
        "https://id.twitch.tv/oauth2/authorize?client_id={}&redirect_uri={}&response_type=code&scope={}&state={}",
        urlencode(&state.twitch_client_id),
        urlencode(&redirect_uri),
        urlencode(&scope),
        urlencode(code),
    )
}

#[derive(Deserialize)]
struct TokenResponse {
    access_token: String,
    refresh_token: String,
    expires_in: i64,
    #[serde(default)]
    scope: Vec<String>,
}

#[derive(Deserialize)]
struct UsersResponse {
    data: Vec<UserData>,
}

#[derive(Deserialize)]
struct UserData {
    id: String,
    login: String,
}

pub async fn exchange_code_for_token(
    state: &AppState,
    authorization_code: &str,
) -> anyhow::Result<(StreamerAuth, String)> {
    let redirect_uri = format!("{}/pair/callback", oauth_callback_base_url());

    let resp: TokenResponse = state
        .http
        .post("https://id.twitch.tv/oauth2/token")
        .query(&[
            ("client_id", state.twitch_client_id.as_str()),
            ("client_secret", state.twitch_client_secret.as_str()),
            ("code", authorization_code),
            ("grant_type", "authorization_code"),
            ("redirect_uri", redirect_uri.as_str()),
        ])
        .send()
        .await?
        .error_for_status()?
        .json()
        .await?;

    let identity: UsersResponse = state
        .http
        .get("https://api.twitch.tv/helix/users")
        .header("Client-Id", &state.twitch_client_id)
        .header("Authorization", format!("Bearer {}", resp.access_token))
        .send()
        .await?
        .error_for_status()?
        .json()
        .await?;

    let user = identity
        .data
        .into_iter()
        .next()
        .ok_or_else(|| anyhow::anyhow!("twitch returned no user for this access token"))?;

    let now = chrono::Utc::now().timestamp();
    let plugin_token = generate_plugin_token();

    let auth = StreamerAuth {
        broadcaster_id: user.id,
        broadcaster_login: user.login,
        access_token: resp.access_token,
        refresh_token: resp.refresh_token,
        scopes: resp.scope,
        expires_at: now + resp.expires_in,
        plugin_token_hash: hash_token(&plugin_token),
        created_at: now,
        updated_at: now,
        event_settings: Default::default(),
    };

    Ok((auth, plugin_token))
}

#[derive(Deserialize)]
struct RefreshResponse {
    access_token: String,
    refresh_token: String,
    expires_in: i64,
    #[serde(default)]
    scope: Vec<String>,
}

pub async fn refresh_access_token(state: &AppState, auth: &StreamerAuth) -> anyhow::Result<StreamerAuth> {
    let resp: RefreshResponse = state
        .http
        .post("https://id.twitch.tv/oauth2/token")
        .query(&[
            ("client_id", state.twitch_client_id.as_str()),
            ("client_secret", state.twitch_client_secret.as_str()),
            ("grant_type", "refresh_token"),
            ("refresh_token", auth.refresh_token.as_str()),
        ])
        .send()
        .await?
        .error_for_status()?
        .json()
        .await?;

    let now = chrono::Utc::now().timestamp();
    Ok(StreamerAuth {
        broadcaster_id: auth.broadcaster_id.clone(),
        broadcaster_login: auth.broadcaster_login.clone(),
        access_token: resp.access_token,
        refresh_token: resp.refresh_token,
        scopes: if resp.scope.is_empty() { auth.scopes.clone() } else { resp.scope },
        expires_at: now + resp.expires_in,
        plugin_token_hash: auth.plugin_token_hash.clone(),
        created_at: auth.created_at,
        updated_at: now,
        event_settings: auth.event_settings.clone(),
    })
}

pub async fn ensure_fresh_token(state: &AppState, login: &str) -> anyhow::Result<StreamerAuth> {
    let auth = state
        .token_store
        .get(login)
        .ok_or_else(|| anyhow::anyhow!("no stored auth for {login}"))?;

    let now = chrono::Utc::now().timestamp();
    if auth.expires_at - now > 300 {
        return Ok(auth);
    }

    let refreshed = refresh_access_token(state, &auth).await?;
    state.token_store.upsert(refreshed.clone())?;
    Ok(refreshed)
}
