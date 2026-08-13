//! `buzz-ffi` — a UniFFI wrapper exposing Buzz's Rust protocol/crypto core to
//! native clients (Swift on iOS, Kotlin on Android).
//!
//! # Scope
//!
//! This crate is deliberately **I/O-free and runtime-free** (no tokio, no
//! websocket). It wraps the pure primitives from [`buzz_core`] and
//! [`buzz_sdk`]:
//!
//! - key generation / parsing (hex + bech32),
//! - event signature + id verification,
//! - typed event builders (channel messages, …) that sign and return JSON,
//! - NIP-44 v2 encryption/decryption,
//! - NIP-42 relay auth event construction.
//!
//! The socket lifecycle (connect, subscribe, reconnect) is intentionally left
//! to the native side (e.g. `URLSessionWebSocketTask` on iOS). This crate just
//! produces and verifies signed bytes.

#![deny(unsafe_code)]

use nostr::nips::nip44::{self, Version};
use nostr::{
    Event, EventBuilder, EventId, JsonUtil, Keys, Kind, PublicKey, RelayUrl, SecretKey, Tag,
    ToBech32,
};
use uuid::Uuid;

uniffi::setup_scaffolding!();

/// Errors surfaced across the FFI boundary.
///
/// Every variant carries a human-readable message so the native layer can
/// present or log it without needing to understand the Rust error taxonomy.
#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum BuzzFfiError {
    /// A supplied key, pubkey, or id was malformed.
    #[error("invalid key material: {msg}")]
    InvalidKey {
        /// Human-readable detail.
        msg: String,
    },
    /// Event JSON failed to parse.
    #[error("invalid event json: {msg}")]
    InvalidEvent {
        /// Human-readable detail.
        msg: String,
    },
    /// Signature or id verification failed.
    #[error("verification failed: {msg}")]
    Verification {
        /// Human-readable detail.
        msg: String,
    },
    /// A builder rejected its inputs.
    #[error("invalid input: {msg}")]
    InvalidInput {
        /// Human-readable detail.
        msg: String,
    },
    /// NIP-44 encrypt/decrypt failed.
    #[error("crypto failure: {msg}")]
    Crypto {
        /// Human-readable detail.
        msg: String,
    },
    /// Signing failed.
    #[error("signing failed: {msg}")]
    Signing {
        /// Human-readable detail.
        msg: String,
    },
}

/// A Nostr identity, in every representation the native layer might need.
#[derive(Debug, Clone, uniffi::Record)]
pub struct BuzzKeypair {
    /// 32-byte secret key, lowercase hex.
    pub secret_hex: String,
    /// `nsec1…` bech32 secret key.
    pub nsec: String,
    /// 32-byte x-only public key, lowercase hex.
    pub public_hex: String,
    /// `npub1…` bech32 public key.
    pub npub: String,
}

impl BuzzKeypair {
    fn from_keys(keys: &Keys) -> Result<Self, BuzzFfiError> {
        let sk = keys.secret_key();
        let pk = keys.public_key();
        Ok(Self {
            secret_hex: sk.to_secret_hex(),
            nsec: sk.to_bech32().map_err(bech32_err)?,
            public_hex: pk.to_hex(),
            npub: pk.to_bech32().map_err(bech32_err)?,
        })
    }
}

fn bech32_err(e: impl std::fmt::Display) -> BuzzFfiError {
    BuzzFfiError::InvalidKey {
        msg: format!("bech32 encoding: {e}"),
    }
}

fn parse_keys(secret: &str) -> Result<Keys, BuzzFfiError> {
    Keys::parse(secret).map_err(|e| BuzzFfiError::InvalidKey {
        msg: format!("could not parse secret key (hex or nsec): {e}"),
    })
}

fn parse_pubkey(pubkey: &str) -> Result<PublicKey, BuzzFfiError> {
    PublicKey::parse(pubkey).map_err(|e| BuzzFfiError::InvalidKey {
        msg: format!("could not parse public key (hex or npub): {e}"),
    })
}

fn parse_secret(secret: &str) -> Result<SecretKey, BuzzFfiError> {
    parse_keys(secret).map(|k| k.secret_key().clone())
}

// ---------------------------------------------------------------------------
// Keys
// ---------------------------------------------------------------------------

/// Generate a fresh random identity.
#[uniffi::export]
pub fn generate_keypair() -> Result<BuzzKeypair, BuzzFfiError> {
    BuzzKeypair::from_keys(&Keys::generate())
}

/// Rehydrate an identity from a secret key in hex or `nsec1…` form.
#[uniffi::export]
pub fn keypair_from_secret(secret: String) -> Result<BuzzKeypair, BuzzFfiError> {
    BuzzKeypair::from_keys(&parse_keys(&secret)?)
}

/// Derive the public identity for a secret key without exposing the secret.
#[uniffi::export]
pub fn public_key_for_secret(secret: String) -> Result<String, BuzzFfiError> {
    Ok(parse_keys(&secret)?.public_key().to_hex())
}

// ---------------------------------------------------------------------------
// Verification
// ---------------------------------------------------------------------------

/// Verify a signed event's id hash and Schnorr signature.
///
/// Returns `Ok(())` when valid; a [`BuzzFfiError::Verification`] otherwise.
/// CPU-bound — call off the main thread on the native side.
#[uniffi::export]
pub fn verify_event_json(event_json: String) -> Result<(), BuzzFfiError> {
    let event = Event::from_json(&event_json)
        .map_err(|e| BuzzFfiError::InvalidEvent { msg: e.to_string() })?;
    buzz_core::verify_event(&event).map_err(|e| BuzzFfiError::Verification { msg: e.to_string() })
}

// ---------------------------------------------------------------------------
// NIP-44 v2
// ---------------------------------------------------------------------------

/// Encrypt `plaintext` to `peer_pubkey` under the sender's `secret` (NIP-44 v2).
#[uniffi::export]
pub fn nip44_encrypt(
    secret: String,
    peer_pubkey: String,
    plaintext: String,
) -> Result<String, BuzzFfiError> {
    let sk = parse_secret(&secret)?;
    let pk = parse_pubkey(&peer_pubkey)?;
    nip44::encrypt(&sk, &pk, plaintext, Version::V2)
        .map_err(|e| BuzzFfiError::Crypto { msg: e.to_string() })
}

/// Decrypt NIP-44 v2 `ciphertext` from `peer_pubkey` under the reader's `secret`.
#[uniffi::export]
pub fn nip44_decrypt(
    secret: String,
    peer_pubkey: String,
    ciphertext: String,
) -> Result<String, BuzzFfiError> {
    let sk = parse_secret(&secret)?;
    let pk = parse_pubkey(&peer_pubkey)?;
    nip44::decrypt(&sk, &pk, &ciphertext).map_err(|e| BuzzFfiError::Crypto { msg: e.to_string() })
}

// ---------------------------------------------------------------------------
// Event builders (sign + serialize)
// ---------------------------------------------------------------------------

fn sign_json(builder: EventBuilder, keys: &Keys) -> Result<String, BuzzFfiError> {
    let event = builder
        .sign_with_keys(keys)
        .map_err(|e| BuzzFfiError::Signing { msg: e.to_string() })?;
    Ok(event.as_json())
}

/// Build, sign, and serialize a channel message (kind 9).
///
/// `channel_id` is the channel UUID; `mentions` are hex pubkeys. Returns the
/// signed event as JSON, ready to be framed as a Nostr `EVENT` and sent over
/// the (native-owned) websocket.
#[uniffi::export]
pub fn sign_channel_message(
    secret: String,
    channel_id: String,
    content: String,
    mentions: Vec<String>,
    broadcast: bool,
) -> Result<String, BuzzFfiError> {
    let keys = parse_keys(&secret)?;
    let channel = Uuid::parse_str(&channel_id).map_err(|e| BuzzFfiError::InvalidInput {
        msg: format!("channel_id must be a UUID: {e}"),
    })?;
    let mention_refs: Vec<&str> = mentions.iter().map(String::as_str).collect();
    let builder = buzz_sdk::build_message(channel, &content, None, &mention_refs, broadcast, &[])
        .map_err(|e| BuzzFfiError::InvalidInput { msg: e.to_string() })?;
    sign_json(builder, &keys)
}

/// Build, sign, and serialize a threaded reply (kind 9) with NIP-10 markers.
///
/// For a Slack-style flat thread, pass the thread root as both
/// `root_event_id` and `parent_event_id`; every reply then carries a single
/// `["e", root, "", "reply"]` marker and hangs directly off the root. For a
/// nested reply, pass the thread root and the immediate parent separately.
#[uniffi::export]
pub fn sign_channel_reply(
    secret: String,
    channel_id: String,
    content: String,
    root_event_id: String,
    parent_event_id: String,
    mentions: Vec<String>,
    broadcast: bool,
) -> Result<String, BuzzFfiError> {
    let keys = parse_keys(&secret)?;
    let channel = Uuid::parse_str(&channel_id).map_err(|e| BuzzFfiError::InvalidInput {
        msg: format!("channel_id must be a UUID: {e}"),
    })?;
    let root = EventId::from_hex(&root_event_id).map_err(|e| BuzzFfiError::InvalidInput {
        msg: format!("root_event_id: {e}"),
    })?;
    let parent = EventId::from_hex(&parent_event_id).map_err(|e| BuzzFfiError::InvalidInput {
        msg: format!("parent_event_id: {e}"),
    })?;
    let thread_ref = buzz_sdk::ThreadRef {
        root_event_id: root,
        parent_event_id: parent,
    };
    let mention_refs: Vec<&str> = mentions.iter().map(String::as_str).collect();
    let builder = buzz_sdk::build_message(
        channel,
        &content,
        Some(&thread_ref),
        &mention_refs,
        broadcast,
        &[],
    )
    .map_err(|e| BuzzFfiError::InvalidInput { msg: e.to_string() })?;
    sign_json(builder, &keys)
}

/// Build, sign, and serialize a NIP-25 reaction (kind 7) to `target_event_id`.
/// `emoji` is the reaction content (e.g. "👍", "❤️").
#[uniffi::export]
pub fn sign_reaction(
    secret: String,
    target_event_id: String,
    emoji: String,
) -> Result<String, BuzzFfiError> {
    let keys = parse_keys(&secret)?;
    let target = EventId::from_hex(&target_event_id).map_err(|e| BuzzFfiError::InvalidInput {
        msg: format!("target_event_id: {e}"),
    })?;
    let builder = buzz_sdk::build_reaction(target, &emoji)
        .map_err(|e| BuzzFfiError::InvalidInput { msg: e.to_string() })?;
    sign_json(builder, &keys)
}

/// Build and sign a typing indicator (kind 20002, ephemeral) for a channel.
/// Content is empty; scoped by the `h` tag. Fire-and-forget.
#[uniffi::export]
pub fn sign_typing(secret: String, channel_id: String) -> Result<String, BuzzFfiError> {
    let keys = parse_keys(&secret)?;
    let tags = vec![parse_tag(["h", &channel_id])?];
    sign_json(EventBuilder::new(Kind::Custom(20002), "").tags(tags), &keys)
}

/// Build and sign a BUD-01 Blossom `t=get` auth event (kind 24242) for
/// downloading relay media. Server-scoped: one token authorizes every blob on
/// `server_host` until it expires (600s). The caller sends it as
/// `Authorization: Nostr <base64>`.
#[uniffi::export]
pub fn sign_blossom_get(secret: String, server_host: String) -> Result<String, BuzzFfiError> {
    let keys = parse_keys(&secret)?;
    let expiration = (nostr::Timestamp::now().as_secs() + 600).to_string();
    let tags = vec![
        parse_tag(["t", "get"])?,
        parse_tag(["expiration", &expiration])?,
        parse_tag(["server", &server_host])?,
    ];
    sign_json(
        EventBuilder::new(Kind::Custom(24242), "Get buzz-media").tags(tags),
        &keys,
    )
}

/// Build and sign a NIP-98 HTTP-auth event (kind 27235) for an authenticated
/// HTTP request (e.g. redeeming an invite via `POST /api/invites/claim`).
///
/// The caller supplies `payload_sha256_hex` = hex SHA-256 of the raw request
/// body (empty string for no body), and a fresh random `nonce`. Returns the
/// signed event JSON; the caller base64-encodes it into the
/// `Authorization: Nostr <base64>` header.
#[uniffi::export]
pub fn sign_http_auth(
    secret: String,
    url: String,
    method: String,
    nonce: String,
    payload_sha256_hex: String,
) -> Result<String, BuzzFfiError> {
    let keys = parse_keys(&secret)?;
    let mut tags = vec![
        parse_tag(["u", &url])?,
        parse_tag(["method", &method])?,
        parse_tag(["nonce", &nonce])?,
    ];
    if !payload_sha256_hex.is_empty() {
        tags.push(parse_tag(["payload", &payload_sha256_hex])?);
    }
    sign_json(EventBuilder::new(Kind::Custom(27235), "").tags(tags), &keys)
}

fn parse_tag<const N: usize>(values: [&str; N]) -> Result<Tag, BuzzFfiError> {
    Tag::parse(values).map_err(|e| BuzzFfiError::InvalidInput {
        msg: format!("tag: {e}"),
    })
}

/// Build and sign a NIP-42 auth event answering a relay `challenge`.
///
/// `relay_url` is the relay's canonical URL (e.g. `wss://relay.example`). The
/// native side sends the returned JSON back as `["AUTH", <event>]`.
#[uniffi::export]
pub fn sign_auth_event(
    secret: String,
    challenge: String,
    relay_url: String,
) -> Result<String, BuzzFfiError> {
    let keys = parse_keys(&secret)?;
    let url = RelayUrl::parse(&relay_url).map_err(|e| BuzzFfiError::InvalidInput {
        msg: format!("relay_url: {e}"),
    })?;
    sign_json(EventBuilder::auth(challenge, url), &keys)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keypair_roundtrips_through_secret() {
        let kp = generate_keypair().expect("generate");
        let from_hex = keypair_from_secret(kp.secret_hex.clone()).expect("from hex");
        let from_nsec = keypair_from_secret(kp.nsec.clone()).expect("from nsec");
        assert_eq!(from_hex.public_hex, kp.public_hex);
        assert_eq!(from_nsec.public_hex, kp.public_hex);
        assert_eq!(
            public_key_for_secret(kp.secret_hex.clone()).expect("pub"),
            kp.public_hex
        );
    }

    #[test]
    fn signed_channel_message_verifies() {
        let kp = generate_keypair().expect("generate");
        let channel = "3f2504e0-4f89-41d3-9a0c-0305e82c3301".to_string();
        let json = sign_channel_message(
            kp.secret_hex.clone(),
            channel,
            "hello from swift".to_string(),
            vec![],
            false,
        )
        .expect("sign");
        verify_event_json(json).expect("verify");
    }

    #[test]
    fn nip44_roundtrips() {
        let alice = generate_keypair().expect("alice");
        let bob = generate_keypair().expect("bob");
        let ct = nip44_encrypt(
            alice.secret_hex.clone(),
            bob.public_hex.clone(),
            "secret message".to_string(),
        )
        .expect("encrypt");
        let pt =
            nip44_decrypt(bob.secret_hex.clone(), alice.public_hex.clone(), ct).expect("decrypt");
        assert_eq!(pt, "secret message");
    }

    #[test]
    fn tampered_event_fails_verification() {
        let kp = generate_keypair().expect("generate");
        let json = sign_channel_message(
            kp.secret_hex.clone(),
            "3f2504e0-4f89-41d3-9a0c-0305e82c3301".to_string(),
            "original".to_string(),
            vec![],
            false,
        )
        .expect("sign");
        let tampered = json.replace("original", "tampered!");
        assert!(verify_event_json(tampered).is_err());
    }

    #[test]
    fn signed_reply_verifies_and_marks_root() {
        let kp = generate_keypair().expect("generate");
        // A plausible 32-byte hex event id for the thread root.
        let root = "a".repeat(64);
        let json = sign_channel_reply(
            kp.secret_hex.clone(),
            "3f2504e0-4f89-41d3-9a0c-0305e82c3301".to_string(),
            "a slack-style reply".to_string(),
            root.clone(),
            root.clone(),
            vec![],
            false,
        )
        .expect("sign reply");
        verify_event_json(json.clone()).expect("verify");
        // Flat thread: a single reply marker pointing at the root.
        assert!(json.contains(&root));
        assert!(json.contains("reply"));
    }

    #[test]
    fn http_auth_event_is_valid_nip98() {
        let kp = generate_keypair().expect("generate");
        let json = sign_http_auth(
            kp.secret_hex.clone(),
            "https://buzz.example/api/invites/claim".to_string(),
            "POST".to_string(),
            "test-nonce".to_string(),
            "a".repeat(64),
        )
        .expect("sign http auth");
        verify_event_json(json.clone()).expect("verify");
        assert!(json.contains("27235"));
        assert!(json.contains("https://buzz.example/api/invites/claim"));
        assert!(json.contains("payload"));
    }

    #[test]
    fn reaction_and_blossom_get_are_valid() {
        let kp = generate_keypair().expect("generate");
        let reaction = sign_reaction(kp.secret_hex.clone(), "a".repeat(64), "👍".to_string())
            .expect("sign reaction");
        verify_event_json(reaction.clone()).expect("verify reaction");
        assert!(reaction.contains("👍"));

        let token = sign_blossom_get(kp.secret_hex.clone(), "buzz.example".to_string())
            .expect("blossom get");
        verify_event_json(token.clone()).expect("verify token");
        assert!(token.contains("24242"));
        assert!(token.contains("buzz.example"));

        let typing = sign_typing(
            kp.secret_hex.clone(),
            "3f2504e0-4f89-41d3-9a0c-0305e82c3301".to_string(),
        )
        .expect("typing");
        verify_event_json(typing.clone()).expect("verify typing");
        assert!(typing.contains("20002"));
    }
}
