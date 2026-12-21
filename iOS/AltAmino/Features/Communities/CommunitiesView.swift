import AltAminoCore
import SwiftUI

/// "My Communities": a grid of tall cover cards with unread badges.
struct CommunitiesView: View {
    @Environment(ChatInbox.self) private var inbox
    @State private var checkInTick = 0
    @State private var toast: String?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: 3)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    Text("My Communities")
                        .font(.system(size: 22, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .layoutPriority(1)
                    Spacer(minLength: 0)
                    checkInButton.fixedSize()
                }
                .padding(.horizontal, 16)

                if inbox.communities.isEmpty {
                    placeholder
                } else {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(inbox.communities) { community in
                            NavigationLink(value: CommunityRoute(community: community)) {
                                CommunityCard(community: community, unread: inbox.unreadCount(community.ndcId))
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .top, spacing: 8) {
            HomeHeader().padding(.vertical, 6).background(.bar)
        }
        .background(Theme.background)
        .refreshable {
            await inbox.load()
            await inbox.checkIns.sync(inbox.communities, force: true)
        }
        // Today's check-ins as the server has them, not just what this device did.
        .task(id: inbox.communities.map(\.ndcId)) { await inbox.checkIns.sync(inbox.communities) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            Task { await inbox.checkIns.sync(inbox.communities) }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sensoryFeedback(.success, trigger: checkInTick)
        .toast($toast)
    }

    /// Check in to all, then the day's Lucky Draw while it's still open. Once both are done it
    /// stays tappable and says so, instead of greying out.
    @ViewBuilder private var checkInButton: some View {
        let checkIns = inbox.checkIns
        let remaining = checkIns.remaining(in: inbox.communities).count
        let allDone = remaining == 0 && !inbox.communities.isEmpty
        let drawFrom = allDone ? inbox.communities.first { checkIns.hasCheckedIn($0.ndcId) } : nil
        Group {
            if let drawFrom, checkIns.luckyDraw == .available {
                pill("Lucky Draw", systemImage: "gift.fill", fill: AnyShapeStyle(Theme.gold), text: .black) {
                    checkIns.offerLuckyDraw(ndcId: drawFrom.ndcId)
                }
            } else if allDone {
                pill("Checked In", systemImage: "checkmark", fill: AnyShapeStyle(.white.opacity(0.12)), text: .white) {
                    toast = checkIns.luckyDraw == .played ? "All checked in, and today's Lucky Draw is played. See you tomorrow!"
                                                          : "You've checked in everywhere today."
                }
            } else {
                pill(checkIns.isCheckingIn ? "Checking In…" : "Check In All (\(remaining))", systemImage: nil,
                     fill: AnyShapeStyle(Theme.purple), text: .white, busy: checkIns.isCheckingIn) {
                    Task {
                        let failed = await checkIns.checkInToAll(inbox.communities)
                        checkInTick += 1
                        if failed > 0 { toast = "Couldn't check in to \(failed) communit\(failed == 1 ? "y" : "ies"). Tap to try again." }
                    }
                }
                .disabled(checkIns.isCheckingIn)
            }
        }
        .animation(.snappy, value: remaining)
        .animation(.snappy, value: checkIns.luckyDraw)
        // After a relaunch this device doesn't know whether today's draw was played.
        .task(id: drawFrom?.ndcId) {
            if let drawFrom { await checkIns.refreshLuckyDraw(ndcId: drawFrom.ndcId) }
        }
    }

    private func pill(_ title: String, systemImage: String?, fill: AnyShapeStyle, text: Color, busy: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if busy {
                    ProgressView().controlSize(.small).tint(text)
                } else if let systemImage {
                    Image(systemName: systemImage)
                }
                Text(title).lineLimit(1)
            }
            .font(.subheadline.weight(.heavy))
            .foregroundStyle(text)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(fill, in: Capsule())
            .contentTransition(.opacity)
        }
        .buttonStyle(PressableStyle())
    }

    @ViewBuilder private var placeholder: some View {
        switch inbox.state {
        case .failed(let error):
            ContentUnavailableView {
                Label("Couldn't load your communities", systemImage: "wifi.exclamationmark")
            } description: {
                Text(error.message)
            } actions: {
                Button("Try Again") { Task { await inbox.load() } }
            }
            .padding(.top, 60)
        default:
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(0..<9, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Theme.surface)
                        .aspectRatio(0.66, contentMode: .fit)
                }
            }
            .padding(.horizontal, 16)
            .redacted(reason: .placeholder)
        }
    }
}

struct CommunityCard: View {
    let community: Community
    let unread: Int

    var body: some View {
        Color.clear
            .aspectRatio(0.66, contentMode: .fit)
            .overlay { RemoteImage(url: community.cover ?? community.icon, maxPixel: 420) }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
            }
            .overlay(alignment: .bottom) {
                Text(community.name)
                    .font(.system(size: 15, weight: .heavy))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 6)
                    .padding(.bottom, 10)
                    .readableOnImages()
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(alignment: .topLeading) {
                RemoteImage(url: community.icon, maxPixel: 150)
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                    .offset(x: -5, y: -5)
            }
            .overlay(alignment: .topTrailing) {
                if unread > 0 {
                    Text("\(unread)")
                        .font(.system(size: 13, weight: .bold))
                        .monospacedDigit()
                        .frame(minWidth: 22, minHeight: 22)
                        .padding(.horizontal, unread > 9 ? 4 : 0)
                        .background(Theme.unreadRed, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.background, lineWidth: 2))
                        .offset(x: 6, y: -6)
                }
            }
            .foregroundStyle(.white)
    }
}

/// Shrinks a little while pressed.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}
