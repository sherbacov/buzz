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
            typingIndicator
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
            vm.onOpen?()
            if ProcessInfo.processInfo.arguments.contains("-uitestOpenThread"), openThread == nil {
                openThread = vm.timeline.topLevel.first { vm.timeline.summary(forRoot: $0.id) != nil }
                    ?? vm.timeline.topLevel.first { $0.id == Seed.deployRootID }
            }
            if ProcessInfo.processInfo.arguments.contains("-uitestReact") {
                let top = vm.timeline.topLevel
                if let first = top.first { vm.react(to: first.id, emoji: "❤️"); vm.react(to: first.id, emoji: "🎉") }
                if top.count > 1 { vm.react(to: top[1].id, emoji: "🚀") }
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
            sendIdentifier: "sendMessage",
            onSend: {
                vm.post(draft)
                draft = ""
            },
            onTyping: { vm.notifyTyping() }
        )
    }

    @ViewBuilder private var typingIndicator: some View {
        let names = vm.typingNames()
        if !names.isEmpty {
            HStack(spacing: 6) {
                Text(typingText(names))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 16).padding(.vertical, 4)
            .transition(.opacity)
        }
    }

    private func typingText(_ names: [String]) -> String {
        switch names.count {
        case 1: return "\(names[0]) is typing…"
        case 2: return "\(names[0]) and \(names[1]) are typing…"
        default: return "\(names[0]) and \(names.count - 1) others are typing…"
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
                ReactionsRow(vm: vm, messageID: message.id)
            }
            Spacer(minLength: 0)
        }
    }
}

/// Reaction pills under a message plus an iMessage-style horizontal emoji
/// picker (a popover, not a dropdown list).
struct ReactionsRow: View {
    let vm: ChannelViewModel
    let messageID: String
    static let palette = ["👍", "❤️", "😂", "🎉", "🚀", "👀", "🙏"]

    @State private var showPicker = false

    var body: some View {
        let pills = vm.reactionPills(for: messageID)
        HStack(spacing: 6) {
            ForEach(pills, id: \.emoji) { pill in
                Button { vm.react(to: messageID, emoji: pill.emoji) } label: {
                    HStack(spacing: 3) {
                        Text(pill.emoji).font(.footnote)
                        Text("\(pill.count)").font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(
                        Capsule().fill(pill.mine
                            ? Color.accentColor.opacity(0.18)
                            : Color(uiColor: .secondarySystemBackground))
                    )
                    .overlay(
                        pill.mine ? Capsule().strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 1) : nil
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pill-\(pill.emoji)")
            }

            Button { showPicker = true } label: {
                Image(systemName: "face.smiling")
                    .font(.footnote).foregroundStyle(.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Capsule().fill(Color(uiColor: .secondarySystemBackground)))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("addReaction")
            .popover(isPresented: $showPicker) {
                HStack(spacing: 10) {
                    ForEach(Self.palette, id: \.self) { emoji in
                        Button {
                            vm.react(to: messageID, emoji: emoji)
                            showPicker = false
                        } label: {
                            Text(emoji).font(.title2)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("react-\(emoji)")
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .presentationCompactAdaptation(.popover)
            }
        }
        .padding(.top, 2)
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
