import Foundation
import UIKit
import Observation

/// NIP-11 relay information — a community's display name and icon.
struct RelayInfo: Sendable, Equatable {
    let name: String?
    let iconDataURI: String?
}

/// Fetches and caches NIP-11 metadata (name + icon) per relay host, so the
/// community rail can show real icons like Slack/Discord.
@MainActor
@Observable
final class CommunityMetaStore {
    private(set) var meta: [String: RelayInfo] = [:]
    private var inFlight: Set<String> = []
    private var iconCache: [String: UIImage] = [:]

    /// Kick off a fetch for `host` if not already known/loading.
    func load(host: String) {
        guard meta[host] == nil, !inFlight.contains(host) else { return }
        inFlight.insert(host)
        Task { await fetch(host) }
    }

    func info(host: String) -> RelayInfo? { meta[host] }

    /// The decoded icon image for a host (cached), if any.
    func icon(host: String) -> UIImage? {
        if let cached = iconCache[host] { return cached }
        guard let uri = meta[host]?.iconDataURI, let image = Self.image(fromDataURI: uri) else { return nil }
        iconCache[host] = image
        return image
    }

    private func fetch(_ host: String) async {
        defer { inFlight.remove(host) }
        guard let url = URL(string: "https://\(host)") else { return }
        var request = URLRequest(url: url)
        request.setValue("application/nostr+json", forHTTPHeaderField: "Accept")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        meta[host] = RelayInfo(name: obj["name"] as? String, iconDataURI: obj["icon"] as? String)
    }

    /// Decode a `data:image/…;base64,…` URI into a UIImage.
    static func image(fromDataURI uri: String) -> UIImage? {
        guard uri.hasPrefix("data:"), let comma = uri.firstIndex(of: ",") else { return nil }
        let base64 = String(uri[uri.index(after: comma)...])
        guard let data = Data(base64Encoded: base64) else { return nil }
        return UIImage(data: data)
    }
}
