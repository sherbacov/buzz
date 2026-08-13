import Foundation

/// Channel metadata decoded from a kind:39000 (NIP-29 group metadata) event.
///
/// The channel id is the event's `d` tag (a UUID); `name`/`about` come from the
/// matching tags; visibility is `open` when a `public` tag is present.
public struct ChannelMeta: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let name: String
    public let about: String?
    public let isOpen: Bool

    public init(id: String, name: String, about: String? = nil, isOpen: Bool = false) {
        self.id = id
        self.name = name
        self.about = about
        self.isOpen = isOpen
    }

    /// Decode from a kind:39000 event JSON. Returns `nil` if it isn't a
    /// well-formed metadata event with a `d` tag.
    public init?(eventJSON: String) {
        guard let data = eventJSON.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tags = obj["tags"] as? [[String]] else { return nil }

        func value(_ key: String) -> String? {
            tags.first { $0.first == key && $0.count >= 2 }?[1]
        }
        func present(_ key: String) -> Bool { tags.contains { $0.first == key } }

        guard let id = value("d") else { return nil }
        self.id = id
        self.name = value("name") ?? id
        self.about = value("about")
        self.isOpen = present("public")
    }
}
