import Foundation

/// A channel message (kind 9) decoded from a signed Nostr event.
///
/// Threading follows NIP-10 markers: a message is a **reply** when it carries
/// an `e` tag marked `root` or `reply`; ``threadRootID`` is the thread it
/// belongs to (the `root`-marked id, or — for a flat/direct reply — the single
/// `reply`-marked id). Top-level messages have `threadRootID == nil`.
public struct Message: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let pubkey: String
    public let content: String
    public let createdAt: Date
    public let channelID: String?
    /// The thread this message replies into, or `nil` for a top-level message.
    public let threadRootID: String?

    /// Memberwise initializer — useful for seed/mock data and previews.
    public init(
        id: String,
        pubkey: String,
        content: String,
        createdAt: Date,
        channelID: String?,
        threadRootID: String?
    ) {
        self.id = id
        self.pubkey = pubkey
        self.content = content
        self.createdAt = createdAt
        self.channelID = channelID
        self.threadRootID = threadRootID
    }

    /// Decode from an event JSON string. Returns `nil` if the JSON isn't a
    /// well-formed event object.
    public init?(eventJSON: String) {
        guard let data = eventJSON.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        self.init(event: obj)
    }

    /// Decode from a parsed event dictionary.
    public init?(event obj: [String: Any]) {
        guard let id = obj["id"] as? String,
              let pubkey = obj["pubkey"] as? String else { return nil }
        self.id = id
        self.pubkey = pubkey
        self.content = obj["content"] as? String ?? ""
        let ts = (obj["created_at"] as? NSNumber)?.doubleValue ?? 0
        self.createdAt = Date(timeIntervalSince1970: ts)

        let tags = (obj["tags"] as? [[String]]) ?? []
        self.channelID = tags.first { $0.first == "h" }?.dropFirst().first

        // NIP-10: prefer the explicit `root` marker; fall back to a `reply`
        // marker (flat thread → the single e-tag points at the root).
        var rootMarked: String?
        var replyMarked: String?
        for tag in tags where tag.first == "e" && tag.count >= 2 {
            let marker = tag.count >= 4 ? tag[3] : ""
            switch marker {
            case "root": rootMarked = tag[1]
            case "reply": replyMarked = tag[1]
            default: break
            }
        }
        self.threadRootID = rootMarked ?? replyMarked
    }

    /// Whether this message opens/continues a thread rather than the channel.
    public var isReply: Bool { threadRootID != nil }
}

/// Slack-style thread summary shown on a root message in the channel timeline:
/// a reply count, the participating avatars, and the last-reply time.
public struct ThreadSummary: Sendable, Equatable {
    public let rootID: String
    public let replyCount: Int
    /// Distinct repliers, in first-reply order (drives the avatar cluster).
    public let participantPubkeys: [String]
    public let lastReplyAt: Date
}

/// A pure, testable view over a channel's messages that produces the two
/// surfaces a Slack-style UI needs: the **top-level timeline** and, per root,
/// the **thread** (its replies + summary).
///
/// It is a value type — rebuild it from the current message set whenever the
/// timeline changes (dedup by id is handled here).
public struct ChannelTimeline: Sendable, Equatable {
    /// All known messages for the channel, deduped by id, oldest-first.
    public let messages: [Message]

    private let byRoot: [String: [Message]]

    public init(_ messages: [Message]) {
        // Dedup by id (relays can redeliver), then sort oldest-first.
        var seen = Set<String>()
        let deduped = messages
            .filter { seen.insert($0.id).inserted }
            .sorted { $0.createdAt < $1.createdAt }
        self.messages = deduped

        var grouped: [String: [Message]] = [:]
        for m in deduped {
            if let root = m.threadRootID {
                grouped[root, default: []].append(m)
            }
        }
        self.byRoot = grouped
    }

    /// Messages that render in the channel timeline: everything that is not a
    /// reply (Slack keeps replies out of the main channel view).
    public var topLevel: [Message] {
        messages.filter { !$0.isReply }
    }

    /// Replies belonging to a thread root, oldest-first.
    public func replies(forRoot rootID: String) -> [Message] {
        byRoot[rootID] ?? []
    }

    /// The Slack-style summary for a root, or `nil` if it has no replies.
    public func summary(forRoot rootID: String) -> ThreadSummary? {
        guard let replies = byRoot[rootID], !replies.isEmpty else { return nil }
        var participants: [String] = []
        var seen = Set<String>()
        for r in replies where seen.insert(r.pubkey).inserted {
            participants.append(r.pubkey)
        }
        return ThreadSummary(
            rootID: rootID,
            replyCount: replies.count,
            participantPubkeys: participants,
            lastReplyAt: replies.map(\.createdAt).max() ?? .distantPast
        )
    }
}
