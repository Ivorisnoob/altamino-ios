import AltAminoCore
import SwiftUI

/// The top of a community: its cover fading into the theme colour, the icon, name, member count
/// and the purple Leaderboards button.
struct CommunityBanner: View {
    let home: CommunityHome
    let theme: CommunityTheme
    let topInset: CGFloat
    let onLeaderboards: () -> Void

    var body: some View {
        let community = home.community
        ZStack(alignment: .bottomLeading) {
            RemoteImage(url: community.cover ?? community.icon, maxPixel: 1200)
                .frame(height: topInset + 150)
                .frame(maxWidth: .infinity)
                .clipped()
                .overlay(LinearGradient(colors: [.black.opacity(0.35), .clear, theme.accent.opacity(0.75), theme.accent],
                                        startPoint: .top, endPoint: .bottom))
                .accessibilityHidden(true)

            HStack(alignment: .center, spacing: 12) {
                RemoteImage(url: community.icon, maxPixel: 240)
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.85), lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
                VStack(alignment: .leading, spacing: 6) {
                    Text(community.name)
                        .font(.system(size: 21, weight: .heavy))
                        .lineLimit(2)
                    HStack(spacing: 8) {
                        (Text(community.membersCount.formatted()).font(.system(size: 15, weight: .heavy))
                         + Text(" Members").font(.system(size: 13, weight: .semibold)))
                        if !home.layout.leaderboards.isEmpty {
                            Button(action: onLeaderboards) {
                                Label("Leaderboards", systemImage: "crown.fill")
                                    .font(.system(size: 12, weight: .bold))
                                    .labelStyle(TightLabelStyle())
                                    .padding(.horizontal, 8)
                                    .frame(height: 22)
                                    .background(Color(hex: "#8B3FE0"), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
                .foregroundStyle(.white)
                .readableOnImages()
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
        }
        .background(theme.accent)
    }
}

/// The community's tabs: a scrolling row of names, the picked one bold and underlined.
struct CommunityTabStrip: View {
    let tabs: [CommunityPage]
    let selection: CommunityPage
    let theme: CommunityTheme
    let onSelect: (CommunityPage) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 22) {
                    ForEach(tabs, id: \.self) { tab in
                        let picked = tab == selection
                        Button { onSelect(tab) } label: {
                            Text(tab.title)
                                .font(.system(size: 16, weight: picked ? .heavy : .medium))
                                .foregroundStyle(.white.opacity(picked ? 1 : 0.78))
                                .padding(.vertical, 10)
                                .overlay(alignment: .bottom) {
                                    Capsule().fill(.white).frame(height: 3).opacity(picked ? 1 : 0)
                                }
                        }
                        .buttonStyle(.plain)
                        .id(tab)
                        .accessibilityAddTraits(picked ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 14)
            }
            .scrollIndicators(.hidden)
            .onChange(of: selection) { _, tab in withAnimation(.snappy) { proxy.scrollTo(tab, anchor: .center) } }
            .onAppear { proxy.scrollTo(selection, anchor: .center) }
        }
        .background(theme.accent)
        .animation(.snappy(duration: 0.2), value: selection)
    }
}

/// Back and the "•••" menu over the cover; once the cover scrolls away, a bar in the theme
/// colour with the community's name and its tabs.
struct CommunityTopBar: View {
    let home: CommunityHome
    let theme: CommunityTheme
    let collapsed: Bool
    let tabs: [CommunityPage]
    let selection: CommunityPage
    let onBack: () -> Void
    let onSelect: (CommunityPage) -> Void
    let onShare: URL?
    let onLeave: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                circleButton("chevron.left", label: "Back", action: onBack)
                if collapsed {
                    RemoteImage(url: home.community.icon, maxPixel: 120)
                        .frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    Text(home.community.name)
                        .font(.system(size: 17, weight: .heavy))
                        .lineLimit(1)
                        .transition(.opacity)
                }
                Spacer()
                if onShare != nil || onLeave != nil {
                    Menu {
                        if let onShare {
                            ShareLink(item: onShare) { Label("Share Community", systemImage: "square.and.arrow.up") }
                        }
                        if let onLeave {
                            Button(role: .destructive, action: onLeave) { Label("Leave Community", systemImage: "rectangle.portrait.and.arrow.right") }
                        }
                    } label: {
                        circleLabel("ellipsis")
                    }
                    .accessibilityLabel("More")
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .frame(height: 46)
            if collapsed {
                CommunityTabStrip(tabs: tabs, selection: selection, theme: theme, onSelect: onSelect)
                    .transition(.opacity)
            }
        }
        .background {
            theme.accent
                .ignoresSafeArea(edges: .top)
                .opacity(collapsed ? 1 : 0)
                .shadow(color: .black.opacity(collapsed ? 0.3 : 0), radius: 6, y: 2)
        }
        .animation(.snappy(duration: 0.2), value: collapsed)
    }

    private func circleButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { circleLabel(symbol) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
    }

    private func circleLabel(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .bold))
            .frame(width: 36, height: 36)
            .background(.black.opacity(collapsed ? 0 : 0.28), in: Circle())
            .contentShape(Circle())
    }
}

/// Amino's floating bar at the bottom of a community: Menu, who's online, a red + for a new post,
/// your chats here and your profile.
struct CommunityBottomBar: View {
    @Environment(AminoSession.self) private var session
    @Environment(ChatInbox.self) private var inbox
    let home: CommunityHome
    let theme: CommunityTheme
    let onMenu: () -> Void
    let onOnline: () -> Void
    let onCompose: () -> Void
    let onChats: () -> Void
    let onMe: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            item("Menu", action: onMenu) {
                Image(systemName: "line.3.horizontal").font(.system(size: 22, weight: .semibold))
            }
            item("Online", action: onOnline) { online }
            Button(action: onCompose) {
                Image(systemName: "plus")
                    .font(.system(size: 24, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 50, height: 50)
                    .background(Color(hex: "#E5252A"), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 1))
                    .shadow(color: Color(hex: "#E5252A").opacity(0.45), radius: 8, y: 2)
            }
            .buttonStyle(PressableStyle())
            .frame(maxWidth: .infinity)
            .accessibilityLabel("New post")
            item("Chats", action: onChats) {
                Image(systemName: "bubble.left.and.text.bubble.right.fill")
                    .font(.system(size: 20))
                    .overlay(alignment: .topTrailing) { badge(inbox.unreadCount(home.ndcId), color: Theme.unreadRed) }
            }
            item("Me", action: onMe) {
                Avatar(user: home.me ?? session.me, size: 28)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 64)
        .background(Color(hex: "#2B2B30").opacity(0.94), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }

    private var online: some View {
        let people = Array((home.online?.people ?? []).prefix(2))
        return HStack(spacing: -10) {
            if people.isEmpty {
                Image(systemName: "bolt.fill").font(.system(size: 20))
            } else {
                ForEach(people, id: \.uid) { person in
                    Avatar(user: person, size: 26)
                        .overlay(Circle().strokeBorder(Color(hex: "#2B2B30"), lineWidth: 1.5))
                }
            }
        }
        .overlay(alignment: .topTrailing) { badge(home.online?.count ?? 0, color: Color(hex: "#2ECC71")) }
    }

    @ViewBuilder private func badge(_ count: Int, color: Color) -> some View {
        if count > 0 {
            Text(count > 99 ? "99+" : "\(count)")
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
                .frame(minWidth: 17, minHeight: 17)
                .background(color, in: Capsule())
                .offset(x: 9, y: -7)
        }
    }

    private func item<Icon: View>(_ title: String, action: @escaping () -> Void, @ViewBuilder icon: () -> Icon) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                icon().frame(height: 28)
                Text(title).font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

extension CommunityPage {
    /// The icon and colour Amino gives each page in the side menu.
    var symbol: String {
        switch self {
        case .guidelines: "book.closed.fill"
        case .featured: "star.fill"
        case .latest: "clock.fill"
        case .publicChats: "bubble.left.and.bubble.right.fill"
        case .leaderboards: "crown.fill"
        case .following: "person.2.fill"
        case .myChats: "bubble.left.fill"
        case .catalog: "books.vertical.fill"
        case .other: "square.grid.2x2.fill"
        }
    }

    var tint: Color {
        switch self {
        case .guidelines: Color(hex: "#7E6BF0")
        case .featured: Color(hex: "#F5A623")
        case .latest: Color(hex: "#4A90E2")
        case .publicChats: Color(hex: "#2ECC9A")
        case .leaderboards: Color(hex: "#8B3FE0")
        case .following: Color(hex: "#E85D9A")
        case .myChats: Color(hex: "#26C6DA")
        case .catalog: Color(hex: "#F2C230")
        case .other: Color(hex: "#888888")
        }
    }
}
