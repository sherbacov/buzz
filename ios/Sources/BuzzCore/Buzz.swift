import Foundation

// Idiomatic Swift surface over the UniFFI-generated bindings
// (`Generated/buzz_ffi.swift`). The generated free functions and the
// `BuzzKeypair` / `BuzzFfiError` types live in this same module, so we simply
// re-shape them into something that reads naturally from SwiftUI code.

/// A Buzz identity (Nostr keypair) with every representation the app needs.
public struct BuzzIdentity: Sendable, Equatable {
    public let secretHex: String
    public let nsec: String
    public let publicHex: String
    public let npub: String

    init(_ kp: BuzzKeypair) {
        self.secretHex = kp.secretHex
        self.nsec = kp.nsec
        self.publicHex = kp.publicHex
        self.npub = kp.npub
    }

    /// Create a brand-new random identity.
    public static func generate() throws -> BuzzIdentity {
        BuzzIdentity(try generateKeypair())
    }

    /// Rehydrate an identity from a secret key in hex or `nsec1…` form.
    public static func fromSecret(_ secret: String) throws -> BuzzIdentity {
        BuzzIdentity(try keypairFromSecret(secret: secret))
    }
}

/// Stateless protocol/crypto operations backed by the Rust core.
///
/// This is a thin, testable facade — it holds no keys and does no I/O. The
/// websocket lifecycle lives in ``RelayClient``.
public enum BuzzCrypto {
    /// Verify an event's id hash and Schnorr signature. Throws on failure.
    public static func verify(eventJSON: String) throws {
        try verifyEventJson(eventJson: eventJSON)
    }

    /// NIP-44 v2 encrypt `plaintext` to `peerPubkey` under `secret`.
    public static func encrypt(secret: String, peerPubkey: String, plaintext: String) throws -> String {
        try nip44Encrypt(secret: secret, peerPubkey: peerPubkey, plaintext: plaintext)
    }

    /// NIP-44 v2 decrypt `ciphertext` from `peerPubkey` under `secret`.
    public static func decrypt(secret: String, peerPubkey: String, ciphertext: String) throws -> String {
        try nip44Decrypt(secret: secret, peerPubkey: peerPubkey, ciphertext: ciphertext)
    }
}

/// Builders that produce signed, wire-ready event JSON.
public struct BuzzSigner: Sendable {
    private let secret: String

    /// - Parameter secret: the identity secret (hex or `nsec1…`).
    public init(secret: String) {
        self.secret = secret
    }

    /// Build + sign a channel message (kind 9). Returns event JSON.
    public func channelMessage(
        channelID: String,
        content: String,
        mentions: [String] = [],
        broadcast: Bool = false
    ) throws -> String {
        try signChannelMessage(
            secret: secret,
            channelId: channelID,
            content: content,
            mentions: mentions,
            broadcast: broadcast
        )
    }

    /// Build + sign a threaded reply (kind 9) with NIP-10 markers.
    ///
    /// For a Slack-style flat thread, pass the thread root as both `rootID` and
    /// `parentID` (the default). Returns event JSON.
    public func reply(
        channelID: String,
        content: String,
        rootID: String,
        parentID: String? = nil,
        mentions: [String] = [],
        broadcast: Bool = false
    ) throws -> String {
        try signChannelReply(
            secret: secret,
            channelId: channelID,
            content: content,
            rootEventId: rootID,
            parentEventId: parentID ?? rootID,
            mentions: mentions,
            broadcast: broadcast
        )
    }

    /// Build + sign a NIP-25 reaction (kind 7) to `targetID`. Returns event JSON.
    public func reaction(to targetID: String, emoji: String) throws -> String {
        try signReaction(secret: secret, targetEventId: targetID, emoji: emoji)
    }

    /// Build + sign an ephemeral typing indicator (kind 20002) for a channel.
    public func typing(channelID: String) throws -> String {
        try signTyping(secret: secret, channelId: channelID)
    }

    /// Build + sign a NIP-42 auth event answering a relay challenge.
    public func authEvent(challenge: String, relayURL: String) throws -> String {
        try signAuthEvent(secret: secret, challenge: challenge, relayUrl: relayURL)
    }
}
