import SwiftUI
import UIKit

/// Everything the avatar needs for one person: display name, an optional seed
/// emoji, and an optional profile picture URL (kind:0).
struct AvatarInfo: Hashable {
    let name: String
    let emoji: String?
    let pictureURL: URL?
    let pubkey: String
}

/// A round avatar. Priority: profile picture → seed emoji → name initial.
struct Avatar: View {
    var emoji: String? = nil
    var pictureURL: URL? = nil
    var name: String = ""
    let pubkey: String
    var size: CGFloat = 32
    /// For relay media that needs a NIP-98 header (AsyncImage can't send one).
    var imageStore: AuthedImageStore? = nil

    var body: some View {
        Group {
            if let url = pictureURL, let store = imageStore {
                if let image = store.image(for: url) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    glyph
                }
            } else if let url = pictureURL {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        glyph
                    }
                }
            } else {
                glyph
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private var glyph: some View {
        Circle().fill(color).overlay(content)
    }

    @ViewBuilder private var content: some View {
        if let emoji {
            Text(emoji).font(.system(size: size * 0.55))
        } else {
            Text(initial).font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(.white)
        }
    }

    private var initial: String {
        String(name.trimmingCharacters(in: .whitespaces).first.map(String.init)?.uppercased() ?? "?")
    }

    private var color: Color {
        // Deterministic hue from the pubkey so each person keeps one color.
        var hash: UInt64 = 1_469_598_103_934_665_603
        for byte in pubkey.utf8 { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
        let hue = Double(hash % 360) / 360.0
        return Color(hue: hue, saturation: 0.5, brightness: 0.7)
    }
}

/// An overlapping cluster of avatars — the thread participants, Slack-style.
struct AvatarCluster: View {
    let people: [AvatarInfo]
    var size: CGFloat = 22
    var max: Int = 3
    var imageStore: AuthedImageStore? = nil

    var body: some View {
        HStack(spacing: -size * 0.35) {
            ForEach(Array(people.prefix(max).enumerated()), id: \.offset) { _, info in
                Avatar(emoji: info.emoji, pictureURL: info.pictureURL, name: info.name,
                       pubkey: info.pubkey, size: size, imageStore: imageStore)
                    .overlay(Circle().stroke(Color(uiColor: .systemBackground), lineWidth: 1.5))
            }
        }
    }
}
