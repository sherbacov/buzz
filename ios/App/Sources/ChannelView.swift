import SwiftUI
import BuzzCore

/// The channel timeline. Top-level messages only (Slack keeps replies in the
/// thread), each thread root carrying an "N replies" affordance that opens the
/// thread panel.
struct ChannelView: View {
    @Environment(AppModel.self) private var model
    @State private var vm: ChannelViewModel
    @State private var draft = ""
    @State private var openThread: Message?

    init(identity: BuzzIdentity) {
        _vm = State(initialValue: ChannelViewModel(identity: identity))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                timeline
                composer
            }
            .navigationTitle("#\(vm.channelName)")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $openThread) { root in
                ThreadView(vm: vm, root: root)
            }
            .onAppear {
                // Screenshot/UI-test hook: deep-link straight into the seeded thread.
                if ProcessInfo.processInfo.arguments.contains("-uitestOpenThread") {
                    openThread = vm.timeline.topLevel.first { $0.id == Seed.deployRootID }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let npub = model.identity?.npub {
                            Text(npub)
                        }
                        Button("Forget identity", role: .destructive) {
                            model.forgetIdentity()
                        }
                    } label: {
                        Avatar(emoji: vm.emoji(vm.myPubkey), pubkey: vm.myPubkey, size: 28)
                    }
                }
            }
        }
    }

    private var timeline: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                ForEach(vm.timeline.topLevel) { message in
                    VStack(alignment: .leading, spacing: 6) {
                        MessageRow(vm: vm, message: message)
                        if let summary = vm.timeline.summary(forRoot: message.id) {
                            ThreadRepliesRow(vm: vm, summary: summary)
                                .onTapGesture { openThread = message }
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    private var composer: some View {
        HStack(spacing: 8) {
            TextField("Message #\(vm.channelName)", text: $draft, axis: .vertical)
                .textFieldStyle(.roundedBorder)
            Button {
                vm.post(draft)
                draft = ""
            } label: {
                Image(systemName: "arrow.up.circle.fill").font(.title2)
            }
            .accessibilityIdentifier("sendMessage")
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(12)
        .background(.bar)
    }
}

/// One message: avatar, author, time, content.
struct MessageRow: View {
    let vm: ChannelViewModel
    let message: Message

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Avatar(emoji: vm.emoji(message.pubkey), pubkey: message.pubkey)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(vm.displayName(message.pubkey)).font(.subheadline).fontWeight(.semibold)
                    Text(message.createdAt, format: .dateTime.hour().minute())
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Text(message.content).font(.body)
            }
            Spacer(minLength: 0)
        }
    }
}

/// The Slack-style "N replies · avatars · last reply time" affordance under a
/// thread root in the channel timeline.
struct ThreadRepliesRow: View {
    let vm: ChannelViewModel
    let summary: ThreadSummary

    var body: some View {
        HStack(spacing: 8) {
            AvatarCluster(people: summary.participantPubkeys.map { (vm.emoji($0), $0) })
            Text("^[\(summary.replyCount) reply](inflect: true)")
                .font(.footnote).fontWeight(.semibold).foregroundStyle(.tint)
            Text("Last reply \(summary.lastReplyAt, format: .relative(presentation: .named))")
                .font(.caption2).foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.leading, 42)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
