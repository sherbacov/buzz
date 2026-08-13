import SwiftUI
import UIKit

/// A small round avatar: an emoji glyph on a color derived from the pubkey.
struct Avatar: View {
    let emoji: String
    let pubkey: String
    var size: CGFloat = 32

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .overlay(Text(emoji).font(.system(size: size * 0.55)))
    }

    private var color: Color {
        // Deterministic hue from the pubkey so each person keeps one color.
        var hash: UInt64 = 1_469_598_103_934_665_603
        for byte in pubkey.utf8 { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
        let hue = Double(hash % 360) / 360.0
        return Color(hue: hue, saturation: 0.35, brightness: 0.85)
    }
}

/// An overlapping cluster of avatars — the thread participants, Slack-style.
struct AvatarCluster: View {
    let people: [(emoji: String, pubkey: String)]
    var size: CGFloat = 22
    var max: Int = 3

    var body: some View {
        HStack(spacing: -size * 0.35) {
            ForEach(Array(people.prefix(max).enumerated()), id: \.offset) { _, p in
                Avatar(emoji: p.emoji, pubkey: p.pubkey, size: size)
                    .overlay(Circle().stroke(Color(uiColor: .systemBackground), lineWidth: 1.5))
            }
        }
    }
}
