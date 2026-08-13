import Foundation
import Observation
import BuzzCore

/// Holds the workspace's channels and vends a per-channel ``ChannelViewModel``,
/// cached so each channel keeps its state (posted messages, open threads) as
/// the user navigates in and out.
///
/// Seeded today; when the live path lands this is where a channel-list
/// subscription (kind:39002 membership) feeds `channels`.
@MainActor
@Observable
final class WorkspaceModel {
    let identity: BuzzIdentity
    let channels: [Channel]
    let agents = AgentRegistry()

    private var cache: [String: ChannelViewModel] = [:]

    init(identity: BuzzIdentity, channels: [Channel] = Seed.channels()) {
        self.identity = identity
        self.channels = channels
        Seed.agentPubkeys.forEach { agents.add($0) }
    }

    func viewModel(for channel: Channel) -> ChannelViewModel {
        if let existing = cache[channel.id] { return existing }
        let vm = ChannelViewModel(
            identity: identity,
            channelID: channel.id,
            channelName: channel.name,
            seed: channel.seed,
            agents: agents
        )
        cache[channel.id] = vm
        return vm
    }
}
