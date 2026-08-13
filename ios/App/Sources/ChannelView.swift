import SwiftUI
import UIKit
import BuzzCore

/// The channel timeline. Top-level messages only (Slack keeps replies in the
/// thread), each thread root carrying an "N replies" affordance that opens the
/// thread panel.
struct ChannelView: View {
    let vm: ChannelViewModel
    @State private var draft = ""
    @State private var openThread: Message?
    @State private var mentionPubkeys: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            timeline
            mentionSuggestions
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
            if ProcessInfo.processInfo.arguments.contains("-uitestDraft"), draft.isEmpty {
                draft = "hey @"
            }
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
                        MessageRow(vm: vm, message: message, onMention: insertMention,
                                   onReply: { openThread = $0 })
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
                vm.post(draft, mentions: Array(mentionPubkeys))
                draft = ""
                mentionPubkeys = []
            },
            onTyping: { vm.notifyTyping() }
        )
    }

    // MARK: - Mentions

    /// The partial `@query` currently being typed at the end of the draft.
    private var mentionQuery: String? {
        guard let range = draft.range(of: "(^|\\s)@[\\p{L}0-9_\\-]*$", options: .regularExpression),
              let at = draft[range].lastIndex(of: "@") else { return nil }
        return String(draft[draft.index(after: at)...])
    }

    @ViewBuilder private var mentionSuggestions: some View {
        if let query = mentionQuery {
            let candidates = vm.mentionCandidates(query)
            if !candidates.isEmpty {
                VStack(spacing: 0) {
                    ForEach(candidates) { candidate in
                        Button { pickMention(candidate) } label: {
                            HStack(spacing: 10) {
                                Avatar(emoji: candidate.avatar.emoji, pictureURL: candidate.avatar.pictureURL,
                                       name: candidate.name, pubkey: candidate.id, size: 26, imageStore: vm.imageStore)
                                Text(candidate.name).font(.subheadline)
                                if candidate.isAgent {
                                    Text("AGENT")
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(Capsule().fill(Color.accentColor.opacity(0.18)))
                                        .foregroundStyle(.tint)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("mention-\(candidate.name)")
                        if candidate.id != candidates.last?.id { Divider().padding(.leading, 50) }
                    }
                }
                .background(Color(uiColor: .secondarySystemBackground))
            }
        }
    }

    /// Replace the trailing `@query` with the picked name and record its pubkey.
    private func pickMention(_ candidate: ChannelViewModel.MentionCandidate) {
        if let range = draft.range(of: "@[\\p{L}0-9_\\-]*$", options: .regularExpression) {
            draft.replaceSubrange(range, with: "@\(candidate.name) ")
        }
        mentionPubkeys.insert(candidate.id)
    }

    /// Tapping an author's name inserts an @mention into the draft.
    private func insertMention(pubkey: String, name: String) {
        if !draft.isEmpty && !draft.hasSuffix(" ") { draft += " " }
        draft += "@\(name) "
        mentionPubkeys.insert(pubkey)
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
    /// Tapping the author name inserts an @mention (channel timeline only).
    var onMention: ((String, String) -> Void)? = nil
    /// Open this message as a thread (channel timeline only).
    var onReply: ((Message) -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            let info = vm.avatarInfo(message.pubkey)
            Avatar(emoji: info.emoji, pictureURL: info.pictureURL, name: info.name,
                   pubkey: message.pubkey, imageStore: vm.imageStore)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    authorName
                    Text(message.createdAt, format: .dateTime.hour().minute())
                        .font(.caption2).foregroundStyle(.secondary)
                }
                MarkdownText(text: message.content).font(.body)
                ReactionsRow(vm: vm, messageID: message.id)
            }
            Spacer(minLength: 0)
        }
        .contextMenu { messageActions }
    }

    @ViewBuilder private var messageActions: some View {
        ControlGroup {
            ForEach(["👍", "❤️", "😂", "🎉"], id: \.self) { emoji in
                Button { vm.react(to: message.id, emoji: emoji) } label: { Text(emoji) }
            }
        }
        if let onReply {
            Button { onReply(message) } label: { Label("Reply in thread", systemImage: "arrowshape.turn.up.left") }
        }
        Button { UIPasteboard.general.string = message.content } label: {
            Label("Copy message", systemImage: "doc.on.doc")
        }
        Button {
            UIPasteboard.general.string = "buzz://message?channel=\(vm.channelID)&id=\(message.id)"
        } label: {
            Label("Copy link", systemImage: "link")
        }
        if let onMarkUnread = vm.onMarkUnread {
            Button { onMarkUnread() } label: { Label("Mark unread", systemImage: "envelope.badge") }
        }
    }

    @ViewBuilder private var authorName: some View {
        let name = vm.displayName(message.pubkey)
        if let onMention {
            Button { onMention(message.pubkey, name) } label: {
                Text(name).font(.subheadline).fontWeight(.semibold)
            }
            .buttonStyle(.plain)
        } else {
            Text(name).font(.subheadline).fontWeight(.semibold)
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
