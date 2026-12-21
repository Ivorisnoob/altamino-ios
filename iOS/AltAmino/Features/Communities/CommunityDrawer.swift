import AltAminoCore
import SwiftUI

/// Amino's side menu: a rail of your communities on the left (with unread counts and Exit), and
/// the community's own menu: your profile card with level and check-in, Home, the community's
/// pages, See More, and Options.
struct CommunityDrawer: View {
    @Environment(AminoSession.self) private var session
    @Environment(ChatInbox.self) private var inbox
    let home: CommunityHome
    let theme: CommunityTheme
    let current: CommunityPage
    let onClose: () -> Void
    let onSelect: (CommunityPage) -> Void
    let onMembers: () -> Void
    let onExit: () -> Void
    let onOpen: (Community) -> Void
    let onLeave: (() -> Void)?

    @State private var showsMore = false
    @State private var isCheckingIn = false

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture(perform: onClose)
                    .accessibilityLabel("Close menu")
                    .accessibilityAddTraits(.isButton)
                HStack(spacing: 0) {
                    rail
                    panel
                }
                .frame(width: min(350, proxy.size.width * 0.88))
                .background {
                    ZStack {
                        RemoteImage(url: home.community.cover ?? home.community.icon, maxPixel: 800)
                            .blur(radius: 18)
                            .clipped()
                        theme.deep.opacity(0.78)
                    }
                    .ignoresSafeArea()
                }
                .gesture(DragGesture(minimumDistance: 20).onEnded { value in
                    if value.translation.width < -60 { onClose() }
                })
            }
        }
    }

    // MARK: - Communities rail

    private var rail: some View {
        VStack(spacing: 10) {
            Button(action: onExit) {
                VStack(spacing: 2) {
                    Image(systemName: "rectangle.portrait.and.arrow.forward")
                        .font(.system(size: 20, weight: .semibold))
                        .scaleEffect(x: -1)
                    Text("Exit").font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(.white)
                .frame(width: 54, height: 52)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Exit community")

            ScrollView {
                VStack(spacing: 12) {
                    ForEach(inbox.communities) { community in
                        let isHere = community.ndcId == home.ndcId
                        Button { if !isHere { onOpen(community) } } label: {
                            RemoteImage(url: community.icon, maxPixel: 160)
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(.white, lineWidth: isHere ? 2 : 0))
                                .overlay(alignment: .topTrailing) {
                                    let unread = inbox.unreadCount(community.ndcId)
                                    if unread > 0 {
                                        Text(unread > 99 ? "99+" : "\(unread)")
                                            .font(.system(size: 10, weight: .heavy))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 4)
                                            .frame(minWidth: 17, minHeight: 17)
                                            .background(Theme.unreadRed, in: Capsule())
                                            .offset(x: 6, y: -6)
                                    }
                                }
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityLabel(community.name)
                    }
                }
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
        }
        .frame(width: 64)
        .background(.black.opacity(0.35))
    }

    // MARK: - Menu

    private var panel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                profileCard
                    .padding(.bottom, 10)
                row("Home", symbol: "house.fill", tint: Color(hex: "#4A90E2"), picked: current == home.layout.startTab) {
                    onSelect(home.layout.startTab)
                }
                ForEach(home.layout.menu, id: \.self) { page in
                    row(page.title, symbol: page.symbol, tint: page.tint, picked: current == page) { onSelect(page) }
                }
                if !home.layout.moreMenu.isEmpty {
                    Button { withAnimation(.snappy) { showsMore.toggle() } } label: {
                        HStack {
                            Text("See More…").font(.system(size: 16, weight: .semibold))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .bold))
                                .rotationEffect(.degrees(showsMore ? 90 : 0))
                        }
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 6)
                        .frame(height: 40)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if showsMore {
                        ForEach(home.layout.moreMenu, id: \.self) { page in
                            row(page.title, symbol: page.symbol, tint: page.tint, picked: current == page) { onSelect(page) }
                        }
                    }
                }

                Text("Options")
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.horizontal, 6)
                    .padding(.top, 12)
                row("All Members", symbol: "person.3.fill", tint: Color(hex: "#5C6BC0"), picked: false, action: onMembers)
                if let link = home.community.link {
                    ShareLink(item: link) {
                        rowLabel("Share Community", symbol: "square.and.arrow.up", tint: Color(hex: "#26A69A"), picked: false)
                    }
                    .buttonStyle(.plain)
                }
                if let onLeave {
                    row("Leave Community", symbol: "rectangle.portrait.and.arrow.right", tint: Theme.unreadRed, picked: false, action: onLeave)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 14)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
    }

    /// Your avatar, name, level and reputation here, and the week's check-ins.
    private var profileCard: some View {
        let me = home.me ?? session.me
        let streak = me?.checkInStreak ?? 0
        let checkIns = inbox.checkIns
        let checkedIn = checkIns.hasCheckedIn(home.ndcId)
        let canDraw = checkedIn && checkIns.luckyDraw == .available
        // This week's check-ins: the streak's place in its current run of seven.
        let filled = streak == 0 ? 0 : (streak % 7 == 0 ? 7 : streak % 7)
        return VStack(spacing: 8) {
            Avatar(user: me, size: 76)
            NameText(user: me, font: .system(size: 18, weight: .heavy))
            if let me {
                HStack(spacing: 6) {
                    LevelBadge(level: me.level, size: 10)
                    Text("\(me.reputation.formatted()) Rep")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { day in
                    let done = day < filled
                    Circle()
                        .fill(done ? Theme.accent : .white.opacity(0.18))
                        .frame(width: 14, height: 14)
                        .overlay { if done { Image(systemName: "checkmark").font(.system(size: 7, weight: .black)).foregroundStyle(.black) } }
                    if day < 6 {
                        Rectangle().fill(.white.opacity(0.25)).frame(height: 2)
                    }
                }
            }
            .padding(.horizontal, 8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Check-in streak \(streak) days")
            if canDraw {
                Button { checkIns.offerLuckyDraw(ndcId: home.ndcId) } label: {
                    Label("Lucky Draw", systemImage: "gift.fill")
                        .font(.system(size: 14, weight: .heavy))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(Theme.gold, in: Capsule())
                }
                .buttonStyle(PressableStyle())
            } else {
                Button {
                    isCheckingIn = true
                    Task {
                        if await checkIns.checkIn(home.ndcId) { await home.loadMe() }
                        isCheckingIn = false
                    }
                } label: {
                    ZStack {
                        Text(checkedIn ? "Checked In Today" : "Check In").opacity(isCheckingIn ? 0 : 1)
                        if isCheckingIn { ProgressView().tint(.white) }
                    }
                    .font(.system(size: 14, weight: .heavy))
                    .foregroundStyle(checkedIn ? .white.opacity(0.7) : .black)
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background(checkedIn ? AnyShapeStyle(.white.opacity(0.12)) : AnyShapeStyle(Theme.accent), in: Capsule())
                }
                .buttonStyle(PressableStyle())
                .disabled(checkedIn || isCheckingIn)
            }
        }
        .task(id: checkedIn) {
            if checkedIn {
                await checkIns.refreshLuckyDraw(ndcId: home.ndcId)
            } else {
                // Maybe checked in elsewhere (another device, or a lost answer).
                await checkIns.sync([home.community], force: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func row(_ title: String, symbol: String, tint: Color, picked: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { rowLabel(title, symbol: symbol, tint: tint, picked: picked) }
            .buttonStyle(.plain)
    }

    private func rowLabel(_ title: String, symbol: String, tint: Color, picked: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(tint, in: Circle())
            Text(title)
                .font(.system(size: 17, weight: picked ? .heavy : .semibold))
                .foregroundStyle(.white)
            Spacer()
        }
        .padding(.horizontal, 6)
        .frame(height: 46)
        .background(picked ? .white.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
    }
}
