import AltAminoCore
import AltAminoLive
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

    init(ndcId: Int, threadId: String) {
        self.ndcId = ndcId
        self.threadId = threadId
    }

    static func == (a: Self, b: Self) -> Bool { a.ndcId == b.ndcId && a.threadId == b.threadId }
    func hash(into h: inout Hasher) { h.combine(ndcId); h.combine(threadId) }
}

struct CommunityRoute: Hashable {
    let community: Community
}

/// Pushes screens onto the current tab's stack. Every push goes through the stack's path, so
/// SwiftUI never mixes path pushes with item/isPresented ones (that mix broke Back after See All).
struct Navigator {
    var path: Binding<NavigationPath>?

    @MainActor func push<V: Hashable>(_ value: V) {
        DebugLog.log("nav", "push \(V.self)")
        path?.wrappedValue.append(value)
    }

    @MainActor func pop(_ count: Int = 1) {
        guard let path else { return }
        path.wrappedValue.removeLast(min(count, path.wrappedValue.count))
    }
}

private struct NavigatorKey: EnvironmentKey {
    nonisolated(unsafe) static let defaultValue = Navigator()
}

extension EnvironmentValues {
    var navigator: Navigator {
        get { self[NavigatorKey.self] }
        set { self[NavigatorKey.self] = newValue }
    }
}

struct MainTabView: View {
    @Environment(ChatInbox.self) private var inbox
    @Environment(LiveCenter.self) private var live
    @State private var tab: Tab = .communities
    @State private var discoverPath = NavigationPath()
    @State private var communitiesPath = NavigationPath()
    @State private var chatsPath = NavigationPath()
    @State private var storePath = NavigationPath()

    enum Tab { case discover, communities, chats, store }

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack(path: $discoverPath) {
                DiscoverView()
                    .withAppDestinations()
            }
            .handlesAppLinks(Navigator(path: $discoverPath))
            .environment(\.navigator, Navigator(path: $discoverPath))
            .tabItem { Label("Discover", systemImage: "safari.fill") }
            .tag(Tab.discover)

            NavigationStack(path: $communitiesPath) {
                CommunitiesView()
                    .withAppDestinations()
            }
            .handlesAppLinks(Navigator(path: $communitiesPath))
            .environment(\.navigator, Navigator(path: $communitiesPath))
            .tabItem { Label("Communities", systemImage: "square.grid.2x2.fill") }
            .tag(Tab.communities)

            NavigationStack(path: $chatsPath) {
                ChatsView()
                    .withAppDestinations()
            }
            .handlesAppLinks(Navigator(path: $chatsPath))
            .environment(\.navigator, Navigator(path: $chatsPath))
            .tabItem { Label("Chats", systemImage: "bubble.left.and.bubble.right.fill") }
            .badge(inbox.totalUnread)
            .tag(Tab.chats)

            NavigationStack(path: $storePath) {
                StoreView()
                    .withAppDestinations()
            }
            .handlesAppLinks(Navigator(path: $storePath))
            .environment(\.navigator, Navigator(path: $storePath))
            .tabItem { Label("Store", systemImage: "storefront.fill") }
            .tag(Tab.store)
        }
        .overlay {
            if let call = live.call, live.showsFloatingWindow {
                FloatingLiveWindow(call: call) { openChat(of: call) }
            }
        }
        .animation(.snappy, value: live.showsFloatingWindow)
        // A check-in anywhere can open the day's Lucky Draw.
        .sheet(item: Bindable(inbox.checkIns).offer) { offer in
            LuckyDrawSheet(checkIns: inbox.checkIns, offer: offer)
        }
        .alert("Voice chat", isPresented: Binding(get: { live.notice != nil }, set: { if !$0 { live.notice = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(live.notice ?? "") }
    }

    /// Back to the voice chat's chat, on the tab you're on.
    private func openChat(of call: LiveCall) {
        let route = ChatRoute(call.thread)
        switch tab {
        case .discover: discoverPath.append(route)
        case .communities: communitiesPath.append(route)
        case .chats: chatsPath.append(route)
        case .store: storePath.append(route)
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
            CommunityHomeView(community: route.community)
        }
        .navigationDestination(for: NotificationsRoute.self) { _ in
            NotificationsView()
        }
        .navigationDestination(for: PeopleRoute.self) { route in
            PeopleListView(route: route)
        }
        .navigationDestination(for: PostRoute.self) { route in
            PostDetailView(route: route)
        }
        .navigationDestination(for: WikiFolderRoute.self) { route in
            WikiFolderView(route: route)
        }
        .navigationDestination(for: SettingsRoute.self) { _ in
            SettingsView()
        }
        .navigationDestination(for: ProfileRoute.self) { route in
            ProfileView(route: route)
        }
        .navigationDestination(for: ChatSettings.self) { settings in
            ChatSettingsView(settings: settings)
        }
        .navigationDestination(for: StoreSectionRoute.self) { route in
            StoreSectionView(route: route)
        }
    }
}

/// The bar at the top of the main tabs: you, search, coins, notifications.
struct HomeHeader: View {
    @Environment(AminoSession.self) private var session

    var body: some View {
        HStack(spacing: 10) {
            if let uid = session.uid {
                NavigationLink(value: ProfileRoute(uid: uid, ndcId: 0, preview: session.me)) {
                    Avatar(user: session.me, size: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("My profile")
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

            NavigationLink(value: NotificationsRoute()) {
                Image(systemName: "bell.fill")
                    .font(.title3)
                    .frame(width: 32, height: 34)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Notifications")
        }
        .padding(.horizontal, 16)
    }
}
