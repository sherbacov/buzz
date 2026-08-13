import Foundation
import Observation

/// Per-channel read state: the last time the user viewed each channel, persisted
/// to `UserDefaults`. Unread = a channel has messages newer than its last-read
/// mark. (Local-only; the Flutter app additionally syncs an encrypted marker.)
@MainActor
@Observable
final class ReadState {
    private var lastRead: [String: Double]
    private let defaultsKey = "bzz.readState.lastRead"

    init() {
        lastRead = (UserDefaults.standard.dictionary(forKey: "bzz.readState.lastRead") as? [String: Double]) ?? [:]
    }

    /// Mark a channel read as of now.
    func markRead(_ channelID: String) {
        lastRead[channelID] = Date().timeIntervalSince1970
        persist()
    }

    /// Mark a channel unread (clears its last-read mark).
    func markUnread(_ channelID: String) {
        lastRead[channelID] = 0
        persist()
    }

    /// Whether `channelID` has activity newer than its last-read mark.
    func isUnread(_ channelID: String, latestAt: Date?) -> Bool {
        guard let latestAt else { return false }
        let read = lastRead[channelID] ?? 0
        return latestAt.timeIntervalSince1970 > read
    }

    private func persist() {
        UserDefaults.standard.set(lastRead, forKey: defaultsKey)
    }
}
