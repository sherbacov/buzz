import SwiftUI
import BuzzCore

/// A Slack-style thread panel: the root message, then its replies, then a
/// reply composer. Opened from the "N replies" row in the channel timeline.
struct ThreadView: View {
    let vm: ChannelViewModel
    let root: Message
    @State private var draft = ""

    private var replies: [Message] { vm.timeline.replies(forRoot: root.id) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    MessageRow(vm: vm, message: root)

                    HStack(spacing: 8) {
                        Text(replies.isEmpty ? "No replies yet" :
                                "^[\(replies.count) reply](inflect: true)")
                            .font(.footnote).foregroundStyle(.secondary)
                        VStack { Divider() }
                    }

                    ForEach(replies) { reply in
                        MessageRow(vm: vm, message: reply)
                    }
                }
                .padding(16)
            }
            composer
        }
        .navigationTitle("Thread")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var composer: some View {
        HStack(spacing: 8) {
            TextField("Reply…", text: $draft, axis: .vertical)
                .textFieldStyle(.roundedBorder)
            Button {
                vm.reply(toRoot: root.id, draft)
                draft = ""
            } label: {
                Image(systemName: "arrow.up.circle.fill").font(.title2)
            }
            .accessibilityIdentifier("sendReply")
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(12)
        .background(.bar)
    }
}
