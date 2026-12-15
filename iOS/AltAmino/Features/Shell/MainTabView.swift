import AltAminoCore
import SwiftUI

/// Where a tap on a chat leads.
struct ChatRoute: Hashable {
    let ndcId: Int
    let threadId: String
    var thread: ChatThread?

    init(_ thread: ChatThread) {
        ndcId = thread.ndcId
        threadId = thread.threadId
        self.thread = thread
    }

    static func == (a: Self, b: Self) -> Bool { a.ndcId == b.ndcId && a.threadId == b.threadId }
    func hash(into h: inout Hasher) { h.combine(ndcId); h.combine(threadId) }
}

struct CommunityRoute: Hashable {
    let community: Community
}

struct MainTabView: View {
    @Environment(ChatInbox.self) private var inbox
    @State private var tab: Tab = .communities

    enum Tab { case communities, chats }

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                CommunitiesView()
                    .withAppDestinations()
            }
            .tabItem { Label("Communities", systemImage: "square.grid.2x2.fill") }
            .tag(Tab.communities)

            NavigationStack {
                ChatsView()
                    .withAppDestinations()
            }
            .tabItem { Label("Chats", systemImage: "bubble.left.and.bubble.right.fill") }
            .badge(inbox.totalUnread)
            .tag(Tab.chats)
        }
    }
}

extension View {
    /// The screens any tab can push.
    func withAppDestinations() -> some View {
        navigationDestination(for: ChatRoute.self) { route in
            ChatView(route: route)
        }
        .navigationDestination(for: CommunityRoute.self) { route in
            CommunityChatsView(community: route.community)
        }
    }
}

/// The bar at the top of the main tabs: you, search, coins, notifications.
struct HomeHeader: View {
    @Environment(AminoSession.self) private var session
    @State private var confirmSignOut = false

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                if let me = session.me { Text(me.nickname) }
                Button("Sign Out", role: .destructive) { confirmSignOut = true }
            } label: {
                Avatar(url: session.me?.icon, size: 34)
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondaryText)
                Text("Search").foregroundStyle(Theme.secondaryText)
                Spacer(minLength: 0)
                Text("EN").font(.footnote.weight(.bold))
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .font(.subheadline)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(.white.opacity(0.1), in: Capsule())

            HStack(spacing: 0) {
                HStack(spacing: 5) {
                    Image(systemName: "a.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color(hex: "#8A5A00"), Color(hex: "#FFC83D"))
                    Text("\(session.coins ?? 0)").font(.subheadline.weight(.bold)).monospacedDigit()
                }
                .padding(.leading, 8)
                .padding(.trailing, 8)
                Image(systemName: "plus")
                    .font(.footnote.weight(.heavy))
                    .frame(width: 30, height: 34)
                    .background(.white.opacity(0.18))
            }
            .frame(height: 34)
            .background(Theme.coinBlue, in: Capsule())
            .clipShape(Capsule())

            Image(systemName: "bell.fill")
                .font(.title3)
                .frame(width: 32, height: 34)
        }
        .padding(.horizontal, 16)
        .confirmationDialog("Sign out of AltAmino?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { Task { await session.signOut() } }
        }
    }
}
