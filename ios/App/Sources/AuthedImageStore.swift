import Foundation
import UIKit
import Observation
import BuzzCore

/// Loads relay media (Blossom) that requires a NIP-98 `Authorization` header —
/// which `AsyncImage` can't send. Fetches with the header, caches by URL, and
/// (being `@Observable`) re-renders avatars when an image arrives.
@MainActor
@Observable
final class AuthedImageStore {
    private let secret: String
    private var cache: [URL: UIImage] = [:]
    private var inFlight: Set<URL> = []

    init(secret: String) { self.secret = secret }

    /// Cached image, or `nil` while it loads (load is kicked off on first miss).
    func image(for url: URL) -> UIImage? {
        if let image = cache[url] { return image }
        if !inFlight.contains(url) {
            inFlight.insert(url)
            Task { await load(url) }
        }
        return nil
    }

    private func load(_ url: URL) async {
        defer { inFlight.remove(url) }
        // Relay media (Blossom) needs a BUD-01 `t=get` token, not NIP-98.
        guard let host = url.host,
              let header = try? Blossom.getAuthorization(secret: secret, host: host) else { return }
        var request = URLRequest(url: url)
        request.setValue(header, forHTTPHeaderField: "Authorization")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let image = UIImage(data: data) else { return }
        cache[url] = image
    }
}
