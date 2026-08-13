import Foundation
import Observation
import BuzzCore

/// Drives a single channel: holds the message set, derives a ``ChannelTimeline``
/// (top-level vs. per-thread), and composes new messages/replies through the
/// Rust core (`BuzzSigner`). Seeded with mock content; posting is real signing.
///
/// When the live path lands, `ingest(_:)` is what `RelayClient.events` feeds.
@MainActor
@Observable
final class ChannelViewModel {
    let channelID: String
    let channelName: String
    let myPubkey: String

    private let signer: BuzzSigner
    private var directory: [String: Person]
    private var raw: [Message]

    private(set) var timeline: ChannelTimeline

    init(identity: BuzzIdentity, channelID: String = Seed.channelID, channelName: String = Seed.channelName) {
        self.channelID = channelID
        self.channelName = channelName
        self.myPubkey = identity.publicHex
        self.signer = BuzzSigner(secret: identity.secretHex)
        self.directory = Seed.directory
        self.raw = Seed.messages()
        self.timeline = ChannelTimeline(Seed.messages())
    }

    // MARK: - Display

    func displayName(_ pubkey: String) -> String {
        if pubkey == myPubkey { return "You" }
        return directory[pubkey]?.name ?? String(pubkey.prefix(8))
    }

    func emoji(_ pubkey: String) -> String {
        if pubkey == myPubkey { return "🫵" }
        return directory[pubkey]?.emoji ?? "👤"
    }

    // MARK: - Compose (real signing via the Rust core)

    func post(_ content: String) {
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty,
              let json = try? signer.channelMessage(channelID: channelID, content: text),
              let message = Message(eventJSON: json) else { return }
        ingest(message)
    }

    func reply(toRoot rootID: String, _ content: String) {
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty,
              let json = try? signer.reply(channelID: channelID, content: text, rootID: rootID),
              let message = Message(eventJSON: json) else { return }
        ingest(message)
    }

    /// Merge one message into the timeline (dedup handled by ``ChannelTimeline``).
    func ingest(_ message: Message) {
        raw.append(message)
        timeline = ChannelTimeline(raw)
    }
}
