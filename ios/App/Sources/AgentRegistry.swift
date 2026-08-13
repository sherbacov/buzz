import Foundation
import Observation

/// The set of mentionable agent pubkeys in the workspace, discovered from
/// kind:10100 (agent profile) events. Agents are mentionable even if they
/// haven't posted, so they're tracked separately from message-author profiles.
@MainActor
@Observable
final class AgentRegistry {
    private(set) var agents: Set<String> = []

    func add(_ pubkey: String) { agents.insert(pubkey) }

    func isAgent(_ pubkey: String) -> Bool { agents.contains(pubkey) }
}
