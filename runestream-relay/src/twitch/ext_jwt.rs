use base64::Engine;
use jsonwebtoken::{decode, Algorithm, DecodingKey, Validation};
use serde::Deserialize;

#[derive(Debug, Deserialize)]
pub struct ExtensionClaims {
    pub channel_id: String,
    #[serde(default)]
    pub role: Option<String>,
}

pub fn verify_extension_jwt(token: &str, secret_base64: &str) -> anyhow::Result<ExtensionClaims> {
    let key_bytes = base64::engine::general_purpose::STANDARD.decode(secret_base64)?;
    let decoding_key = DecodingKey::from_secret(&key_bytes);

    let validation = Validation::new(Algorithm::HS256);
    let data = decode::<ExtensionClaims>(token, &decoding_key, &validation)?;
    Ok(data.claims)
}
