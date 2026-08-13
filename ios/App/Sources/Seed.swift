import Foundation
import BuzzCore

/// A person shown in the mock workspace (display name + avatar glyph). Real
/// Buzz identities come from profile events; this is seed data so the UI can be
/// built and demoed without a live relay.
struct Person: Sendable, Equatable {
    let pubkey: String
    let name: String
    let emoji: String
}

/// A channel in the mock workspace (id + name + its seeded messages).
struct Channel: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let seed: [Message]

    /// Most recent message (any kind) — drives the sidebar preview.
    var lastMessage: Message? { seed.max { $0.createdAt < $1.createdAt } }
}

/// Seed content for the demo workspace.
enum Seed {
    static let alice = Person(pubkey: String(repeating: "a1", count: 32), name: "Alice", emoji: "🦊")
    static let bob = Person(pubkey: String(repeating: "b2", count: 32), name: "Bob", emoji: "🐻")
    static let carol = Person(pubkey: String(repeating: "c3", count: 32), name: "Carol", emoji: "🦉")
    /// A mentionable agent — appears in @-suggestions even without posting.
    static let helperBot = Person(pubkey: String(repeating: "bb", count: 32), name: "helper-bot", emoji: "🤖")

    static var directory: [String: Person] {
        [alice.pubkey: alice, bob.pubkey: bob, carol.pubkey: carol, helperBot.pubkey: helperBot]
    }

    /// Agent pubkeys (kind:10100 in live mode; seeded here for the demo).
    static let agentPubkeys: Set<String> = [helperBot.pubkey]

    static func name(for pubkey: String) -> String {
        directory[pubkey]?.name ?? String(pubkey.prefix(8))
    }

    // Channel ids (valid UUIDs — the Rust core parses them when signing).
    static let engineeringID = "3f2504e0-4f89-41d3-9a0c-0305e82c3301"
    static let generalID = "5a1b2c3d-0000-4000-8000-000000000001"
    static let randomID = "5a1b2c3d-0000-4000-8000-000000000002"

    /// The thread root id used by the engineering channel.
    static let deployRootID = hexID("de")

    // Stable, spaced timestamps.
    private static let base = Date(timeIntervalSince1970: 1_700_000_000)
    private static func at(_ offset: TimeInterval) -> Date { base.addingTimeInterval(offset) }
    // Seed event ids are valid 64-char hex so the Rust core accepts them as
    // reply targets (EventId::from_hex).
    private static func hexID(_ pair: String) -> String { String(repeating: pair, count: 32) }

    static func channels() -> [Channel] {
        [engineering(), general(), random()]
    }

    private static func engineering() -> Channel {
        let ch = engineeringID
        return Channel(id: ch, name: "engineering", seed: [
            Message(id: hexID("11"), pubkey: alice.pubkey, content: "Morning all ☕️",
                    createdAt: at(0), channelID: ch, threadRootID: nil),
            Message(id: deployRootID, pubkey: bob.pubkey, content: "Deploy to staging is red 🔴",
                    createdAt: at(60), channelID: ch, threadRootID: nil),
            // --- thread under the deploy message ---
            Message(id: hexID("01"), pubkey: carol.pubkey, content: "Looking now.",
                    createdAt: at(120), channelID: ch, threadRootID: deployRootID),
            Message(id: hexID("02"), pubkey: alice.pubkey, content: "It's the migration — fixing.",
                    createdAt: at(180), channelID: ch, threadRootID: deployRootID),
            Message(id: hexID("03"), pubkey: bob.pubkey, content: "🙏 thanks",
                    createdAt: at(240), channelID: ch, threadRootID: deployRootID),
            // ---
            Message(id: hexID("22"), pubkey: carol.pubkey, content: "Standup in 5.",
                    createdAt: at(300), channelID: ch, threadRootID: nil),
            Message(id: hexID("44"), pubkey: alice.pubkey,
                    content: """
                    Release status:

                    | Env | Status | ETA |
                    | --- | --- | --- |
                    | staging | 🔴 red | now |
                    | prod | ⏳ pending | Fri |
                    """,
                    createdAt: at(360), channelID: ch, threadRootID: nil),
        ])
    }

    private static func general() -> Channel {
        let ch = generalID
        let welcome = hexID("1f")
        return Channel(id: ch, name: "general", seed: [
            Message(id: welcome, pubkey: alice.pubkey, content: "Welcome to #general 👋",
                    createdAt: at(400), channelID: ch, threadRootID: nil),
            Message(id: hexID("2f"), pubkey: bob.pubkey, content: "glad to be here!",
                    createdAt: at(460), channelID: ch, threadRootID: welcome),
            Message(id: hexID("3f"), pubkey: carol.pubkey, content: "Docs are updated 📚",
                    createdAt: at(520), channelID: ch, threadRootID: nil),
        ])
    }

    private static func random() -> Channel {
        let ch = randomID
        return Channel(id: ch, name: "random", seed: [
            Message(id: hexID("e1"), pubkey: bob.pubkey, content: "anyone up for lunch? 🍜",
                    createdAt: at(600), channelID: ch, threadRootID: nil),
            Message(id: hexID("e2"), pubkey: alice.pubkey, content: "yes 🙋",
                    createdAt: at(660), channelID: ch, threadRootID: nil),
        ])
    }
}
