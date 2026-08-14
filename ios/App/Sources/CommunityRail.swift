import SwiftUI
import UIKit

/// A vertical community rail (Slack/Discord style): one icon per joined
/// community, the active one highlighted, plus an add-community button.
struct CommunityRail: View {
    @Environment(AppModel.self) private var model
    let onAdd: () -> Void
    let onSwitch: (Community) -> Void

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 12) {
                ForEach(model.communities) { community in
                    CommunityIcon(
                        community: community,
                        active: community.id == model.currentCommunity?.id,
                        image: model.communityMeta.icon(host: community.host)
                    ) { onSwitch(community) }
                    .onAppear { model.communityMeta.load(host: community.host) }
                }

                Button(action: onAdd) {
                    Image(systemName: "plus")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.tint)
                        .frame(width: 48, height: 48)
                        .background(Circle().fill(Color(uiColor: .secondarySystemBackground)))
                }
                .accessibilityIdentifier("addCommunity")
            }
            .padding(.vertical, 12)
        }
        .frame(width: 68)
        .background(Color(uiColor: .systemGroupedBackground))
    }
}

private struct CommunityIcon: View {
    let community: Community
    let active: Bool
    let image: UIImage?
    let action: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            // Discord-style selection pill on the leading edge.
            Capsule()
                .fill(active ? Color.accentColor : .clear)
                .frame(width: 4, height: active ? 34 : 0)
                .animation(.snappy, value: active)

            Button(action: action) {
                icon
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: active ? 14 : 24, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: active ? 14 : 24, style: .continuous)
                            .strokeBorder(active ? Color.accentColor : .clear, lineWidth: 2)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("community-\(community.name)")
            .padding(.leading, 6)
        }
    }

    @ViewBuilder private var icon: some View {
        if let image {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            ZStack {
                color
                Text(initial).font(.title3.weight(.bold)).foregroundStyle(.white)
            }
        }
    }

    private var initial: String {
        String(community.name.first.map(String.init)?.uppercased() ?? "#")
    }

    private var color: Color {
        var hash: UInt64 = 1_469_598_103_934_665_603
        for byte in community.host.utf8 { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
        return Color(hue: Double(hash % 360) / 360.0, saturation: 0.5, brightness: 0.65)
    }
}
