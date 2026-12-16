import AltAminoCore
import SwiftUI

/// Discover's "Live now": chats that are live right now in any community, two to a row. Each card
/// shows the chat's picture with a Live tag and its community, then the title and how many are in it.
struct LiveNowSection: View {
    let chats: [LiveNowChat]

    var body: some View {
        if !chats.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Live now")
                    .font(.system(size: 22, weight: .heavy))
                    .padding(.horizontal, 16)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(chats) { chat in
                        NavigationLink(value: ChatRoute(chat.thread)) { LiveNowCard(chat: chat) }
                            .buttonStyle(PressableStyle())
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }
}

private struct LiveNowCard: View {
    let chat: LiveNowChat

    var body: some View {
        let thread = chat.thread
        VStack(alignment: .leading, spacing: 0) {
            RemoteImage(url: thread.background ?? thread.icon, maxPixel: 600)
                .frame(height: 120)
                .frame(maxWidth: .infinity)
                .clipped()
                .background(Theme.surfaceRaised)
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 4) {
                        Avatar(user: thread.host, size: 24)
                            .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                        Label("Live", systemImage: symbol(thread.liveKind))
                            .labelStyle(TightLabelStyle())
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .frame(height: 20)
                            .background(Color(hex: "#1FAE8C"), in: Capsule())
                    }
                    .padding(6)
                }
                .overlay(alignment: .bottomLeading) {
                    if let community = chat.community {
                        HStack(spacing: 4) {
                            RemoteImage(url: community.icon, maxPixel: 80)
                                .frame(width: 16, height: 16)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                            Text(community.name)
                                .font(.system(size: 11, weight: .heavy))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .frame(height: 22)
                        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .padding(6)
                    }
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(thread.title ?? "Chat")
                    .font(.system(size: 15, weight: .bold))
                    .lineLimit(1)
                Label("\(thread.membersCount)", systemImage: "person.fill")
                    .labelStyle(TightLabelStyle())
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .foregroundStyle(.white)
            .padding(8)
        }
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(thread.title ?? "Chat"), live\(chat.community.map { " in \($0.name)" } ?? ""), \(thread.membersCount) members")
    }

    private func symbol(_ kind: LiveKind) -> String {
        switch kind {
        case .video: "video.fill"
        case .screening: "play.rectangle.fill"
        case .avatar: "person.wave.2.fill"
        default: "waveform"
        }
    }
}
