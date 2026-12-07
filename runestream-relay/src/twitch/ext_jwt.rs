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

#[derive(Debug, Deserialize)]
pub struct BitsReceiptClaims {
    pub topic: String,
    pub data: BitsReceiptData,
}

#[derive(Debug, Deserialize)]
pub struct BitsReceiptData {
    #[serde(rename = "transactionId")]
    pub transaction_id: String,
    #[allow(dead_code)]
    pub time: String,
    #[serde(rename = "userId")]
    #[allow(dead_code)]
    pub user_id: String,
    pub product: BitsReceiptProduct,
}

#[derive(Debug, Deserialize)]
pub struct BitsReceiptProduct {
    pub sku: String,
    #[serde(rename = "displayName")]
    #[allow(dead_code)]
    pub display_name: String,
    pub cost: BitsReceiptCost,
}

#[derive(Debug, Deserialize)]
pub struct BitsReceiptCost {
    pub amount: String,
}

pub fn verify_bits_receipt(token: &str, secret_base64: &str) -> anyhow::Result<BitsReceiptData> {
    let key_bytes = base64::engine::general_purpose::STANDARD.decode(secret_base64)?;
    let decoding_key = DecodingKey::from_secret(&key_bytes);

    let validation = Validation::new(Algorithm::HS256);
    let data = decode::<BitsReceiptClaims>(token, &decoding_key, &validation)?;
    if data.claims.topic != "bits_transaction_receipt" {
        anyhow::bail!("unexpected receipt topic: {}", data.claims.topic);
    }
    Ok(data.claims.data)
}
