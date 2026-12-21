import AltAminoCore
import SwiftUI

/// A community, laid out like Amino's: the cover with its icon, name, members and Leaderboards,
/// the community's own tabs (from its settings), and a floating bar with the side menu, who's
/// online, a new post, your chats here and your profile. Scrolling past the cover pins a compact
/// bar with the name and the tabs.
struct CommunityHomeView: View {
    @Environment(AminoSession.self) private var session
    @Environment(ChatInbox.self) private var inbox
    @Environment(\.dismiss) private var dismiss
    @Environment(\.navigator) private var navigator
    let community: Community

    @State private var home: CommunityHome?
    @State private var page: CommunityPage?
    @State private var collapsed = false
    @State private var showsMenu = false
    @State private var showsActivity = false
    @State private var composing: ComposeKind?
    @State private var choosingCompose = false
    @State private var isJoining = false
    @State private var confirmLeave = false
    @State private var error: String?

    private var joined: Bool { inbox.isJoined(community.ndcId) }

    var body: some View {
        GeometryReader { proxy in
            if let home {
                content(home, topInset: proxy.safeAreaInsets.top)
            } else {
                Theme.background.ignoresSafeArea()
            }
        }
        .background(Theme.background)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .onAppear {
            if home == nil { home = CommunityHome(session: session, community: community) }
        }
        .confirmationDialog("Leave \(community.name)?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave Community", role: .destructive) {
                Task {
                    do { try await inbox.leave(community.ndcId) } catch { self.error = AminoError.wrap(error).message }
                }
            }
        }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
    }

    private func content(_ home: CommunityHome, topInset: CGFloat) -> some View {
        let theme = CommunityTheme(home.community)
        let current = page ?? home.layout.startTab
        let tabs = home.layout.homeTabs
        return ScrollView {
            VStack(spacing: 0) {
                CommunityBanner(home: home, theme: theme, topInset: topInset) { select(.leaderboards) }
                    .onGeometryChange(for: Bool.self) { geometry in
                        geometry.frame(in: .named("community")).maxY < topInset + 50
                    } action: { isUnder in
                        collapsed = isUnder
                    }
                CommunityTabStrip(tabs: tabs, selection: current, theme: theme, onSelect: select)
                    .opacity(collapsed ? 0 : 1)
                CommunityPageView(home: home, page: current, joined: joined, theme: theme,
                                  compose: { composing = .post }, composeWiki: { composing = .wiki })
                    .padding(.bottom, 120)
            }
        }
        .coordinateSpace(.named("community"))
        .scrollIndicators(.hidden)
        .ignoresSafeArea(edges: .top)
        .refreshable { await refresh(home, current) }
        .overlay(alignment: .top) {
            CommunityTopBar(home: home, theme: theme, collapsed: collapsed, tabs: tabs, selection: current,
                            onBack: { dismiss() }, onSelect: select,
                            onShare: home.community.link, onLeave: joined ? { confirmLeave = true } : nil)
        }
        .overlay(alignment: .bottom) { bottom(home, theme: theme) }
        .overlay {
            if showsMenu {
                CommunityDrawer(home: home, theme: theme, current: current,
                                onClose: { withAnimation(.snappy) { showsMenu = false } },
                                onSelect: { picked in
                                    withAnimation(.snappy) { showsMenu = false }
                                    select(picked)
                                },
                                onMembers: {
                                    withAnimation(.snappy) { showsMenu = false }
                                    showsActivity = true
                                },
                                onExit: { dismiss() },
                                onOpen: { other in
                                    withAnimation(.snappy) { showsMenu = false }
                                    navigator.pop()
                                    navigator.push(CommunityRoute(community: other))
                                },
                                onLeave: joined ? { confirmLeave = true } : nil)
                    .transition(.move(edge: .leading))
            }
        }
        .animation(.snappy, value: showsMenu)
        .task { if home.state == .idle { await home.load() } }
        .sheet(isPresented: $showsActivity) {
            WhatsHappeningSheet(board: home.activity, community: home.community, theme: theme) { person in
                showsActivity = false
                navigator.push(ProfileRoute(uid: person.uid, ndcId: community.ndcId, preview: person))
            }
        }
        .sheet(item: $composing) { kind in
            switch kind {
            case .post:
                ComposePostView(feed: home.latest, communityName: home.community.name)
            case .wiki:
                ComposePostView(target: .wiki(ndcId: home.ndcId, onPublished: { entry in navigator.push(PostRoute(post: entry)) }),
                                communityName: home.community.name)
            }
        }
        // The + in the bar: what to write.
        .confirmationDialog("Create", isPresented: $choosingCompose) {
            Button("Blog Post") { composing = .post }
            Button("Wiki Entry") { composing = .wiki }
        }
    }

    @ViewBuilder private func bottom(_ home: CommunityHome, theme: CommunityTheme) -> some View {
        if joined {
            CommunityBottomBar(home: home, theme: theme,
                               onMenu: { withAnimation(.snappy) { showsMenu = true } },
                               onOnline: { showsActivity = true },
                               onCompose: { choosingCompose = true },
                               onChats: { select(.myChats) },
                               onMe: {
                                   guard let uid = session.uid else { return }
                                   navigator.push(ProfileRoute(uid: uid, ndcId: community.ndcId, preview: home.me))
                               })
        } else {
            Button(action: join) {
                ZStack {
                    Text("Join Community").font(.system(size: 17, weight: .heavy)).opacity(isJoining ? 0 : 1)
                    if isJoining { ProgressView().tint(.white) }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(theme.accent, in: Capsule())
                .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
            }
            .buttonStyle(PressableStyle())
            .disabled(isJoining)
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
    }

    private func select(_ picked: CommunityPage) {
        guard page != picked else { return }
        page = picked
    }

    private func join() {
        isJoining = true
        Task {
            do {
                try await inbox.join(community)
                await home?.loadMe()
            } catch {
                self.error = AminoError.wrap(error).message
            }
            isJoining = false
        }
    }

    private func refresh(_ home: CommunityHome, _ page: CommunityPage) async {
        async let info: Void = home.load()
        switch page {
        case .latest: await home.latest.load()
        case .following: await home.following.load()
        case .publicChats: await home.publicChats.load()
        case .leaderboards: await home.leaderboard.show()
        case .guidelines: await home.loadGuidelines(force: true)
        case .myChats: await inbox.list(for: home.ndcId).load()
        case .catalog: await home.wiki.load()
        case .featured, .other: break
        }
        await info
    }
}

/// What the compose sheet writes.
private enum ComposeKind: Identifiable {
    case post, wiki
    var id: Self { self }
}

/// The colours a community page is drawn in, from its theme colour.
struct CommunityTheme {
    /// The community's colour, for the header, tabs and buttons.
    let accent: Color
    /// A darker shade for bars over pictures.
    let deep: Color

    init(_ community: Community) {
        let hex = community.themeColor ?? "#3B3F58"
        accent = Color(hex: hex)
        deep = Self.shade(hex, by: 0.62)
    }

    /// The colour with each channel scaled down (0...1), for a darker shade on iOS 17.
    private static func shade(_ hex: String, by factor: Double) -> Color {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return Color(hex: hex) }
        let r = Double((value >> 16) & 0xFF) / 255, g = Double((value >> 8) & 0xFF) / 255, b = Double(value & 0xFF) / 255
        return Color(red: r * factor, green: g * factor, blue: b * factor)
    }
}
