import SwiftUI
import BuzzCore

/// Live channel list backed by a real relay. Root of the live navigation stack.
struct LiveChannelListView: View {
    @Environment(AppModel.self) private var model
    @State private var workspace: LiveWorkspace
    @State private var path: [ChannelMeta] = []
    @State private var showAddCommunity = false
    @State private var railOpen = false

    private let railWidth: CGFloat = 76

    init(identity: BuzzIdentity, relayURL: URL) {
        _workspace = State(initialValue: LiveWorkspace(identity: identity, relayURL: relayURL))
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .leading) {
                channelList
                    .navigationTitle(model.currentCommunity?.name ?? "Channels")
                    .navigationBarTitleDisplayMode(.inline)
                    .navigationDestination(for: ChannelMeta.self) { channel in
                        ChannelView(vm: workspace.viewModel(for: channel))
                    }
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button { setRail(true) } label: { Image(systemName: "sidebar.left") }
                                .accessibilityIdentifier("openRail")
                        }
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

                // Dim backdrop over the list when the rail is open.
                if railOpen {
                    Color.black.opacity(0.25)
                        .ignoresSafeArea()
                        .onTapGesture { setRail(false) }
                        .transition(.opacity)
                }

                // The rail slides in from the left.
                CommunityRail(onAdd: { showAddCommunity = true }, onSwitch: switchTo)
                    .frame(width: railWidth)
                    .offset(x: railOpen ? 0 : -railWidth)
            }
            .sheet(isPresented: $showAddCommunity) { AddCommunityView() }
            .onAppear {
                if ProcessInfo.processInfo.arguments.contains("-uitestOpenRail") { railOpen = true }
            }
            // Swipe right to open, left to close.
            .simultaneousGesture(
                DragGesture(minimumDistance: 24)
                    .onEnded { value in
                        guard abs(value.translation.width) > abs(value.translation.height) else { return }
                        if value.translation.width > 60 { setRail(true) }
                        else if value.translation.width < -60 { setRail(false) }
                    }
            )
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

    @ViewBuilder private var channelList: some View {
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

    private func switchTo(_ community: Community) {
        setRail(false)
        guard community.id != model.currentCommunity?.id else { return }
        workspace.stop()
        model.switchTo(community)
    }

    private func setRail(_ open: Bool) {
        withAnimation(.snappy) { railOpen = open }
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
