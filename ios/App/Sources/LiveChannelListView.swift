import SwiftUI
import BuzzCore

/// Live channel list backed by a real relay. Root of the live navigation stack.
struct LiveChannelListView: View {
    @Environment(AppModel.self) private var model
    @State private var workspace: LiveWorkspace
    @State private var path: [ChannelMeta] = []

    init(identity: BuzzIdentity, relayURL: URL) {
        _workspace = State(initialValue: LiveWorkspace(identity: identity, relayURL: relayURL))
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if !workspace.connected {
                    ContentUnavailableView {
                        ProgressView()
                    } description: {
                        Text("Connecting to the relay…")
                    }
                } else if workspace.channels.isEmpty {
                    ContentUnavailableView("No channels", systemImage: "tray",
                                           description: Text("You don't have access to any channels yet."))
                } else {
                    List(workspace.channels) { channel in
                        NavigationLink(value: channel) {
                            LiveChannelRow(channel: channel, unread: workspace.isUnread(channel.id))
                        }
                        .accessibilityIdentifier("channel-\(channel.name)")
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Channels")
            .navigationDestination(for: ChannelMeta.self) { channel in
                ChannelView(vm: workspace.viewModel(for: channel))
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let npub = model.identity?.npub { Text(npub) }
                        Button("Leave community") {
                            workspace.stop()
                            model.leaveLive()
                        }
                        Button("Forget identity", role: .destructive) {
                            workspace.stop()
                            model.forgetIdentity()
                        }
                    } label: {
                        Avatar(emoji: "🫵", pubkey: model.identity?.publicHex ?? "", size: 28)
                    }
                }
            }
        }
        .task { workspace.start() }
        .onChange(of: workspace.connected) { _, connected in
            // Screenshot hook: deep-link into a channel once connected.
            if connected, ProcessInfo.processInfo.arguments.contains("-uitestOpenLiveChannel"),
               path.isEmpty,
               let channel = workspace.channels.first(where: { $0.name == "dev-rage" }) ?? workspace.channels.first {
                path = [channel]
            }
        }
    }
}

struct LiveChannelRow: View {
    let channel: ChannelMeta
    var unread: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            Text("# \(channel.name)")
                .font(.body).fontWeight(unread ? .bold : .semibold)
            if !channel.isOpen {
                Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            if unread {
                Circle().fill(Color.accentColor).frame(width: 9, height: 9)
            }
        }
        .padding(.vertical, 4)
    }
}
