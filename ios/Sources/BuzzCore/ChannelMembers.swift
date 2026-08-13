import Foundation

/// One channel member decoded from a kind:39002 (NIP-29 group members) `p` tag:
/// `["p", <pubkey>, "", <role>]`. Agents are members with `role == "bot"`.
public struct ChannelMember: Sendable, Equatable {
    public let pubkey: String
    public let role: String

    public var isBot: Bool { role == "bot" }

    public init(pubkey: String, role: String) {
        self.pubkey = pubkey
        self.role = role
    }
}

public enum ChannelMembership {
    /// Parse a kind:39002 event into its members. Returns `nil` if the JSON
    /// isn't a well-formed members event.
    public static func parse(eventJSON: String) -> [ChannelMember]? {
        guard let data = eventJSON.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (obj["kind"] as? NSNumber)?.intValue == 39002,
              let tags = obj["tags"] as? [[String]] else { return nil }

        return tags.compactMap { tag in
            guard tag.first == "p", tag.count >= 2 else { return nil }
            let role = tag.count >= 4 && !tag[3].isEmpty ? tag[3] : "member"
            return ChannelMember(pubkey: tag[1], role: role)
        }
    }
}
