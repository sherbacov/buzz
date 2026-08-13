import SwiftUI
import BuzzCore

/// The workspace sidebar: the list of channels. Root of the navigation stack —
/// Channels → Channel → Thread.
struct ChannelListView: View {
    @Environment(AppModel.self) private var model
    @State private var workspace: WorkspaceModel
    @State private var path: [Channel] = []

    init(identity: BuzzIdentity) {
        _workspace = State(initialValue: WorkspaceModel(identity: identity))
    }

    var body: some View {
        NavigationStack(path: $path) {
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
            .onAppear {
                // Screenshot/UI-test hook: deep-link into the engineering channel.
                if ProcessInfo.processInfo.arguments.contains("-uitestOpenChannel"),
                   path.isEmpty,
                   let eng = workspace.channels.first(where: { $0.id == Seed.engineeringID }) {
                    path = [eng]
                }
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
