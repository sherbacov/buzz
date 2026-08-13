import SwiftUI
import BuzzCore

/// Live channel list backed by a real relay. Root of the live navigation stack.
struct LiveChannelListView: View {
    @Environment(AppModel.self) private var model
    @State private var workspace: LiveWorkspace
    @State private var path: [ChannelMeta] = []
    @State private var showAddCommunity = false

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
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: ChannelMeta.self) { channel in
                ChannelView(vm: workspace.viewModel(for: channel))
            }
            .toolbar {
                ToolbarItem(placement: .principal) { communitySwitcher }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let npub = model.identity?.npub { Text(npub) }
                        Button("Leave community") {
                            workspace.stop()
                            model.leaveCurrent()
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
            .sheet(isPresented: $showAddCommunity) { AddCommunityView() }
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

    private var communitySwitcher: some View {
        Menu {
            ForEach(model.communities) { community in
                Button { switchTo(community) } label: {
                    Label(community.name,
                          systemImage: community.id == model.currentCommunity?.id ? "checkmark" : "number")
                }
            }
            Divider()
            Button { showAddCommunity = true } label: { Label("Add community…", systemImage: "plus") }
        } label: {
            HStack(spacing: 4) {
                Text(model.currentCommunity?.name ?? "Community").font(.headline)
                Image(systemName: "chevron.down").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("communitySwitcher")
    }

    private func switchTo(_ community: Community) {
        guard community.id != model.currentCommunity?.id else { return }
        workspace.stop()
        model.switchTo(community)
    }
}

/// Sheet for joining another community by invite link.
struct AddCommunityView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var invite = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Invite link") {
                    TextField("https://…/invite/v2.…", text: $invite)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("inviteField")
                }
                if let error = model.errorMessage {
                    Text(error).foregroundStyle(.red).font(.footnote)
                }
            }
            .navigationTitle("Add community")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Join") {
                        Task {
                            await model.joinLive(invite: invite)
                            if model.errorMessage == nil { dismiss() }
                        }
                    }
                    .disabled(invite.isEmpty || model.joining)
                }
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
