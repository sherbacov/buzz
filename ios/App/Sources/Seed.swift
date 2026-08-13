import Foundation
import BuzzCore

/// A person shown in the mock channel (display name + avatar glyph). Real Buzz
/// identities come from profile events; this is seed data so the timeline and
/// thread UI can be built and demoed without a live relay.
struct Person: Sendable, Equatable {
    let pubkey: String
    let name: String
    let emoji: String
}

/// Seed content for the demo channel.
enum Seed {
    static let channelID = "3f2504e0-4f89-41d3-9a0c-0305e82c3301"
    static let channelName = "engineering"

    static let alice = Person(pubkey: String(repeating: "a1", count: 32), name: "Alice", emoji: "🦊")
    static let bob = Person(pubkey: String(repeating: "b2", count: 32), name: "Bob", emoji: "🐻")
    static let carol = Person(pubkey: String(repeating: "c3", count: 32), name: "Carol", emoji: "🦉")

    static var directory: [String: Person] {
        [alice.pubkey: alice, bob.pubkey: bob, carol.pubkey: carol]
    }

    /// A base time so seed messages have stable, spaced timestamps.
    private static let base = Date(timeIntervalSince1970: 1_700_000_000)
    private static func at(_ offset: TimeInterval) -> Date { base.addingTimeInterval(offset) }

    // Seed event ids are valid 64-char hex so the Rust core accepts them as
    // reply targets (EventId::from_hex).
    private static func hexID(_ pair: String) -> String { String(repeating: pair, count: 32) }

    /// The thread root id used by the seeded conversation.
    static let deployRootID = hexID("de")

    static func messages() -> [Message] {
        [
            Message(id: hexID("11"), pubkey: alice.pubkey, content: "Morning all ☕️",
                    createdAt: at(0), channelID: channelID, threadRootID: nil),
            Message(id: deployRootID, pubkey: bob.pubkey, content: "Deploy to staging is red 🔴",
                    createdAt: at(60), channelID: channelID, threadRootID: nil),
            // --- thread under the deploy message ---
            Message(id: hexID("01"), pubkey: carol.pubkey, content: "Looking now.",
                    createdAt: at(120), channelID: channelID, threadRootID: deployRootID),
            Message(id: hexID("02"), pubkey: alice.pubkey, content: "It's the migration — fixing.",
                    createdAt: at(180), channelID: channelID, threadRootID: deployRootID),
            Message(id: hexID("03"), pubkey: bob.pubkey, content: "🙏 thanks",
                    createdAt: at(240), channelID: channelID, threadRootID: deployRootID),
            // ---
            Message(id: hexID("22"), pubkey: carol.pubkey, content: "Standup in 5.",
                    createdAt: at(300), channelID: channelID, threadRootID: nil),
        ]
    }
}
