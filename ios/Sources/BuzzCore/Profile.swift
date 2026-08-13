import Foundation

/// A user profile decoded from a kind:0 (NIP-01 metadata) event. The event
/// `content` is a JSON object with `name`/`display_name`/`picture` fields.
public struct Profile: Sendable, Equatable {
    public let pubkey: String
    public let name: String?
    public let pictureURL: String?

    public init(pubkey: String, name: String?, pictureURL: String?) {
        self.pubkey = pubkey
        self.name = name
        self.pictureURL = pictureURL
    }

    /// Decode from a kind:0 event JSON. Returns `nil` if it isn't a well-formed
    /// metadata event.
    public init?(eventJSON: String) {
        guard let data = eventJSON.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let pubkey = obj["pubkey"] as? String else { return nil }
        self.pubkey = pubkey

        // content is a JSON string holding the profile fields.
        if let content = obj["content"] as? String,
           let cdata = content.data(using: .utf8),
           let profile = try? JSONSerialization.jsonObject(with: cdata) as? [String: Any] {
            let displayName = (profile["display_name"] as? String) ?? (profile["displayName"] as? String)
            self.name = displayName?.nilIfBlank ?? (profile["name"] as? String)?.nilIfBlank
            self.pictureURL = (profile["picture"] as? String)?.nilIfBlank
        } else {
            self.name = nil
            self.pictureURL = nil
        }
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
