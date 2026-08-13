import SwiftUI
import BuzzCore

/// The channel timeline. Top-level messages only (Slack keeps replies in the
/// thread), each thread root carrying an "N replies" affordance that opens the
/// thread panel.
struct ChannelView: View {
    let vm: ChannelViewModel
    @State private var draft = ""
    @State private var openThread: Message?

    var body: some View {
        VStack(spacing: 0) {
            timeline
            composer
        }
        .navigationTitle("#\(vm.channelName)")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $openThread) { root in
            ThreadView(vm: vm, root: root)
        }
        .onChange(of: vm.timeline) {
            // Screenshot/UI-test hook: open the first thread that has replies.
            if ProcessInfo.processInfo.arguments.contains("-uitestOpenThread"), openThread == nil {
                openThread = vm.timeline.topLevel.first { vm.timeline.summary(forRoot: $0.id) != nil }
            }
        }
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("-uitestOpenThread"), openThread == nil {
                openThread = vm.timeline.topLevel.first { vm.timeline.summary(forRoot: $0.id) != nil }
                    ?? vm.timeline.topLevel.first { $0.id == Seed.deployRootID }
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
        MessageComposer(
            placeholder: "Message #\(vm.channelName)",
            text: $draft,
            sendIdentifier: "sendMessage"
        ) {
            vm.post(draft)
            draft = ""
        }
    }
}

/// One message: avatar, author, time, content.
struct MessageRow: View {
    let vm: ChannelViewModel
    let message: Message

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            let info = vm.avatarInfo(message.pubkey)
            Avatar(emoji: info.emoji, pictureURL: info.pictureURL, name: info.name,
                   pubkey: message.pubkey, imageStore: vm.imageStore)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(vm.displayName(message.pubkey)).font(.subheadline).fontWeight(.semibold)
                    Text(message.createdAt, format: .dateTime.hour().minute())
                        .font(.caption2).foregroundStyle(.secondary)
                }
                MarkdownText(text: message.content).font(.body)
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
            AvatarCluster(people: summary.participantPubkeys.map { vm.avatarInfo($0) }, imageStore: vm.imageStore)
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
