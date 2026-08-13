import SwiftUI
import UIKit

/// iMessage/Slack-style message input: a rounded capsule that grows with the
/// text, with the send button tucked inside on the trailing edge. Used by both
/// the channel composer and the thread reply composer.
struct MessageComposer: View {
    let placeholder: String
    @Binding var text: String
    /// Accessibility id for the send button (UI tests tap this).
    let sendIdentifier: String
    let onSend: () -> Void
    /// Called as the user types (for typing indicators).
    var onTyping: (() -> Void)? = nil

    @FocusState private var focused: Bool

    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            HStack(alignment: .bottom, spacing: 4) {
                TextField(placeholder, text: $text, axis: .vertical)
                    .lineLimit(1...6)
                    .focused($focused)
                    .padding(.leading, 14)
                    .padding(.vertical, 8)
                    .onChange(of: text) { _, newValue in
                        if !newValue.isEmpty { onTyping?() }
                    }

                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 28))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(canSend ? Color.accentColor : Color.secondary)
                }
                .accessibilityIdentifier(sendIdentifier)
                .disabled(!canSend)
                .padding(.trailing, 4)
                .padding(.bottom, 3)
            }
            .background(
                Capsule(style: .continuous)
                    .fill(Color(uiColor: .secondarySystemBackground))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(Color(uiColor: .separator), lineWidth: 0.5)
            )
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func send() {
        guard canSend else { return }
        onSend()
    }
}
