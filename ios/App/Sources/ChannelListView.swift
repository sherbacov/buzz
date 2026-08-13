import SwiftUI
import BuzzCore

/// The workspace sidebar: the list of channels. Root of the navigation stack —
/// Channels → Channel → Thread.
struct ChannelListView: View {
    @Environment(AppModel.self) private var model
    @State private var workspace: WorkspaceModel

    init(identity: BuzzIdentity) {
        _workspace = State(initialValue: WorkspaceModel(identity: identity))
    }

    var body: some View {
        NavigationStack {
            List(workspace.channels) { channel in
                NavigationLink(value: channel) {
                    ChannelRow(channel: channel)
                }
                .accessibilityIdentifier("channel-\(channel.name)")
            }
            .listStyle(.plain)
            .navigationTitle("Channels")
            .navigationDestination(for: Channel.self) { channel in
                ChannelView(vm: workspace.viewModel(for: channel))
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let npub = model.identity?.npub { Text(npub) }
                        Button("Forget identity", role: .destructive) { model.forgetIdentity() }
                    } label: {
                        Avatar(emoji: "🫵", pubkey: model.identity?.publicHex ?? "", size: 28)
                    }
                }
            }
        }
    }
}

/// One row in the channel list: `# name` plus a one-line last-message preview.
struct ChannelRow: View {
    let channel: Channel

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("# \(channel.name)").font(.body).fontWeight(.semibold)
            if let last = channel.lastMessage {
                Text("\(Seed.name(for: last.pubkey)): \(last.content)")
                    .font(.footnote).foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
    }
}
