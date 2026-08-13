import Foundation

/// A NIP-25 reaction (kind 7) decoded from a signed event: who reacted, to
/// which event, with what emoji.
public struct Reaction: Sendable, Equatable {
    public let id: String
    public let pubkey: String
    /// The reacted-to event id (the `e` tag).
    public let targetID: String
    /// Reaction content, normalized (`+`→👍, `-`→👎, empty→👍).
    public let emoji: String

    public init?(eventJSON: String) {
        guard let data = eventJSON.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (obj["kind"] as? NSNumber)?.intValue == 7,
              let id = obj["id"] as? String,
              let pubkey = obj["pubkey"] as? String,
              let tags = obj["tags"] as? [[String]] else { return nil }

        // Reactions target the last `e` tag (NIP-25).
        guard let target = tags.last(where: { $0.first == "e" && $0.count >= 2 })?[1] else { return nil }
        self.id = id
        self.pubkey = pubkey
        self.targetID = target

        let content = (obj["content"] as? String) ?? ""
        switch content {
        case "+", "": self.emoji = "👍"
        case "-": self.emoji = "👎"
        default: self.emoji = content
        }
    }
}
