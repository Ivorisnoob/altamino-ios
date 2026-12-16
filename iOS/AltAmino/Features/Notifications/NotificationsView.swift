import AltAminoCore
import SwiftUI

struct NotificationsRoute: Hashable {}

/// Everything that happened: follows, wall comments, likes, new chats and calls, from every community.
struct NotificationsView: View {
    @Environment(AminoSession.self) private var session
    @Environment(ChatInbox.self) private var inbox
    @State private var list: NotificationList?

    var body: some View {
        Group {
            if let list {
                content(list)
            } else {
                Color.clear
            }
        }
        .background(Theme.background)
        .navigationTitle("Notifications")
        .toolbar(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .task {
            if list == nil {
                let fresh = NotificationList(session: session)
                list = fresh
                await fresh.load(communities: inbox.communities.map(\.ndcId))
            }
        }
    }

    @ViewBuilder private func content(_ list: NotificationList) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(list.items) { item in
                    let row = NotificationRow(item: item, community: inbox.community(item.ndcId))
                    Group {
                        if let chat = chatRoute(item) {
                            NavigationLink(value: chat) { row }
                        } else if let who = item.who {
                            NavigationLink(value: ProfileRoute(uid: who.uid, ndcId: item.ndcId, preview: who)) { row }
                        } else {
                            row
                        }
                    }
                    .buttonStyle(RowPressStyle())
                    Divider().overlay(.white.opacity(0.06)).padding(.leading, 70)
                }
            }
        }
        .overlay {
            if list.items.isEmpty {
                if list.state.isLoading || list.state == .idle {
                    ProgressView()
                } else {
                    ContentUnavailableView("No notifications", systemImage: "bell", description: Text("Follows, comments and likes show up here."))
                }
            }
        }
        .refreshable { await list.load(communities: inbox.communities.map(\.ndcId)) }
    }

    /// Chat notifications open the chat; the rest open the person's profile.
    private func chatRoute(_ item: AppNotification) -> ChatRoute? {
        guard [28, 29, 30, 31, 32, 34, 35, 37, 38].contains(item.type), let threadId = item.objectId else { return nil }
        return ChatRoute(ndcId: item.ndcId, threadId: threadId)
    }
}

struct NotificationRow: View {
    let item: AppNotification
    let community: Community?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Avatar(user: item.who, size: 44)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: icon)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(iconColor, in: Circle())
                        .overlay(Circle().strokeBorder(Theme.background, lineWidth: 2))
                        .offset(x: 4, y: 4)
                }
            VStack(alignment: .leading, spacing: 3) {
                (Text(item.who?.nickname ?? "Someone").bold() + Text(" ") + Text(AltMark.plain(item.summary)))
                    .font(.system(size: 15))
                    .lineLimit(2)
                if let text = item.objectText {
                    Text(AltMark.plain(text))
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(2)
                }
                HStack(spacing: 5) {
                    if let community {
                        RemoteImage(url: community.icon, maxPixel: 40).frame(width: 14, height: 14)
                            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                        Text(community.name).lineLimit(1)
                        Text("·")
                    }
                    Text(TimeText.relative(item.createdTime))
                }
                .font(.system(size: 12))
                .foregroundStyle(Theme.tertiaryText)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private var icon: String {
        switch item.type {
        case 1: "person.fill.badge.plus"
        case 3, 4: "text.bubble.fill"
        case 9: "heart.fill"
        case 28: "bubble.left.and.bubble.right.fill"
        case 29, 31: "mic.fill"
        case 30, 32: "video.fill"
        case 37, 38: "play.tv.fill"
        case 55, 57: "a.circle.fill"
        default: "bell.fill"
        }
    }

    private var iconColor: Color {
        switch item.type {
        case 1: Theme.accent
        case 9: Theme.unreadRed
        case 3, 4: Theme.coinBlue
        case 28, 29, 30, 31, 32, 37, 38: Theme.purple
        default: .gray
        }
    }
}
