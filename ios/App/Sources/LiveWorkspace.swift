import Foundation
import Observation
import BuzzCore

/// A live workspace backed by a real relay: connects, discovers channels
/// (kind:39000), subscribes to each channel's messages (kind:9, `#h`), and
/// routes them into per-channel ``ChannelViewModel``s. Posting publishes to the
/// relay via ``RelayClient``.
///
/// Subscription ids double as routing keys: `"disc"` for discovery, and the
/// channel UUID for that channel's messages.
@MainActor
@Observable
final class LiveWorkspace {
    let identity: BuzzIdentity
    private(set) var channels: [ChannelMeta] = []
    private(set) var connected = false

    private let relayURL: URL
    private let client: RelayClient
    private var vms: [String: ChannelViewModel] = [:]
    private var consumer: Task<Void, Never>?

    init(identity: BuzzIdentity, relayURL: URL) {
        self.identity = identity
        self.relayURL = relayURL
        self.client = RelayClient(relayURL: relayURL, signer: BuzzSigner(secret: identity.secretHex))
    }

    func start() {
        guard consumer == nil else { return }
        let client = self.client
        let stream = client.events
        consumer = Task { [weak self] in
            await client.start()
            await client.subscribe(id: "disc", filtersJSON: "[{\"kinds\":[39000]}]")
            for await event in stream {
                await self?.handle(event)
            }
        }
    }

    func stop() {
        consumer?.cancel()
        consumer = nil
        Task { [client] in await client.stop() }
    }

    /// The (cached) view model for a channel — created eagerly on discovery so
    /// incoming messages are never dropped.
    func viewModel(for channel: ChannelMeta) -> ChannelViewModel {
        if let vm = vms[channel.id] { return vm }
        let client = self.client
        let vm = ChannelViewModel(
            identity: identity,
            channelID: channel.id,
            channelName: channel.name,
            directory: [:],
            publish: { json in try? await client.publish(eventJSON: json) }
        )
        vms[channel.id] = vm
        return vm
    }

    // MARK: - Event routing

    private func handle(_ event: RelayClient.SubscriptionEvent) async {
        switch event {
        case .event(let sub, let json):
            if sub == "disc" {
                if let meta = ChannelMeta(eventJSON: json), !channels.contains(where: { $0.id == meta.id }) {
                    channels.append(meta)
                }
            } else if let vm = vms[sub], let message = Message(eventJSON: json) {
                vm.ingest(message)
            }
        case .eose(let sub):
            if sub == "disc" {
                channels.sort { $0.name < $1.name }
                connected = true
                // Eagerly create each channel's VM and subscribe to its messages.
                for channel in channels {
                    _ = viewModel(for: channel)
                    await client.subscribe(
                        id: channel.id,
                        filtersJSON: "[{\"kinds\":[9],\"#h\":[\"\(channel.id)\"],\"limit\":100}]"
                    )
                }
            }
        case .closed:
            break
        }
    }
}
