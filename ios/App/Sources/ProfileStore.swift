import Foundation
import Observation
import BuzzCore

/// Observable cache of user profiles (kind:0), shared across a live workspace's
/// channels so names/avatars resolve everywhere as they arrive.
@MainActor
@Observable
final class ProfileStore {
    private(set) var profiles: [String: Profile] = [:]

    func ingest(_ profile: Profile) {
        profiles[profile.pubkey] = profile
    }

    func name(for pubkey: String) -> String? {
        profiles[pubkey]?.name
    }

    func pictureURL(for pubkey: String) -> URL? {
        guard let raw = profiles[pubkey]?.pictureURL else { return nil }
        return URL(string: raw)
    }
}
