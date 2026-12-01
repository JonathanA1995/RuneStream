use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::RwLock;

use serde::{Deserialize, Serialize};

use crate::models::EventSettingsMap;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct StreamerAuth {
    pub broadcaster_id: String,
    pub broadcaster_login: String,
    pub access_token: String,
    pub refresh_token: String,
    pub scopes: Vec<String>,
    pub expires_at: i64,
    pub plugin_token_hash: String,
    pub created_at: i64,
    pub updated_at: i64,
    #[serde(default)]
    pub event_settings: EventSettingsMap,
}

#[derive(Debug, Default, Serialize, Deserialize)]
struct StoreFile {
    version: u32,
    streamers: HashMap<String, StreamerAuth>,
}

pub struct TokenStore {
    path: PathBuf,
    inner: RwLock<HashMap<String, StreamerAuth>>,
}

impl TokenStore {
    pub fn load(path: PathBuf) -> anyhow::Result<Self> {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)?;
        }

        let streamers = if path.exists() {
            let raw = fs::read_to_string(&path)?;
            let file: StoreFile = serde_json::from_str(&raw)?;
            file.streamers
        } else {
            HashMap::new()
        };

        Ok(Self {
            path,
            inner: RwLock::new(streamers),
        })
    }

    pub fn get(&self, login: &str) -> Option<StreamerAuth> {
        let key = login.to_lowercase();
        self.inner.read().unwrap().get(&key).cloned()
    }

    pub fn get_by_plugin_token_hash(&self, hash: &str) -> Option<StreamerAuth> {
        self.inner
            .read()
            .unwrap()
            .values()
            .find(|auth| auth.plugin_token_hash == hash)
            .cloned()
    }

    pub fn get_by_broadcaster_id(&self, broadcaster_id: &str) -> Option<StreamerAuth> {
        self.inner
            .read()
            .unwrap()
            .values()
            .find(|auth| auth.broadcaster_id == broadcaster_id)
            .cloned()
    }

    pub fn upsert(&self, auth: StreamerAuth) -> anyhow::Result<()> {
        let key = auth.broadcaster_login.to_lowercase();
        let mut guard = self.inner.write().unwrap();
        guard.insert(key, auth);
        self.save(&guard)
    }

    pub fn remove(&self, login: &str) -> anyhow::Result<()> {
        let key = login.to_lowercase();
        let mut guard = self.inner.write().unwrap();
        guard.remove(&key);
        self.save(&guard)
    }

    pub fn all(&self) -> Vec<StreamerAuth> {
        self.inner.read().unwrap().values().cloned().collect()
    }

    fn save(&self, streamers: &HashMap<String, StreamerAuth>) -> anyhow::Result<()> {
        let file = StoreFile {
            version: 1,
            streamers: streamers.clone(),
        };
        let serialized = serde_json::to_string_pretty(&file)?;

        let tmp_path = tmp_path_for(&self.path);
        fs::write(&tmp_path, serialized)?;
        fs::rename(&tmp_path, &self.path)?;
        Ok(())
    }
}

fn tmp_path_for(path: &Path) -> PathBuf {
    let mut tmp = path.as_os_str().to_owned();
    tmp.push(".tmp");
    PathBuf::from(tmp)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn test_path(name: &str) -> PathBuf {
        std::env::temp_dir().join(format!("runestream-persist-test-{name}.json"))
    }

    fn sample_auth(login: &str) -> StreamerAuth {
        StreamerAuth {
            broadcaster_id: "123".to_string(),
            broadcaster_login: login.to_string(),
            access_token: "access".to_string(),
            refresh_token: "refresh".to_string(),
            scopes: vec!["channel:read:subscriptions".to_string()],
            expires_at: 1234567890,
            plugin_token_hash: "hash".to_string(),
            created_at: 1000,
            updated_at: 1000,
            event_settings: HashMap::new(),
        }
    }

    #[test]
    fn upsert_then_reload_survives_restart() {
        let path = test_path("restart");
        let _ = fs::remove_file(&path);

        let store = TokenStore::load(path.clone()).unwrap();
        store.upsert(sample_auth("SomeStreamer")).unwrap();
        drop(store);

        let reloaded = TokenStore::load(path.clone()).unwrap();
        let auth = reloaded.get("somestreamer").expect("entry should survive reload");
        assert_eq!(auth.broadcaster_login, "SomeStreamer");
        assert_eq!(auth.access_token, "access");

        let _ = fs::remove_file(&path);
    }

    #[test]
    fn lookup_is_case_insensitive_and_keyed_by_login() {
        let path = test_path("case-insensitive");
        let _ = fs::remove_file(&path);

        let store = TokenStore::load(path.clone()).unwrap();
        store.upsert(sample_auth("MixedCase")).unwrap();

        assert!(store.get("mixedcase").is_some());
        assert!(store.get("MIXEDCASE").is_some());
        assert!(store.get("nope").is_none());

        let _ = fs::remove_file(&path);
    }

    #[test]
    fn remove_deletes_entry_and_persists_removal() {
        let path = test_path("remove");
        let _ = fs::remove_file(&path);

        let store = TokenStore::load(path.clone()).unwrap();
        store.upsert(sample_auth("ToRemove")).unwrap();
        store.remove("toremove").unwrap();
        drop(store);

        let reloaded = TokenStore::load(path.clone()).unwrap();
        assert!(reloaded.get("toremove").is_none());

        let _ = fs::remove_file(&path);
    }

    #[test]
    fn get_by_plugin_token_hash_finds_matching_entry() {
        let path = test_path("by-hash");
        let _ = fs::remove_file(&path);

        let store = TokenStore::load(path.clone()).unwrap();
        store.upsert(sample_auth("HashLookup")).unwrap();

        let found = store.get_by_plugin_token_hash("hash").expect("should find by hash");
        assert_eq!(found.broadcaster_login, "HashLookup");
        assert!(store.get_by_plugin_token_hash("wrong-hash").is_none());

        let _ = fs::remove_file(&path);
    }
}
