import AltAminoCore
import SwiftUI

/// "My Communities": a grid of tall cover cards with unread badges.
struct CommunitiesView: View {
    @Environment(ChatInbox.self) private var inbox
    @State private var checkInTick = 0

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: 3)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("My Communities")
                        .font(.system(size: 28, weight: .heavy))
                    Spacer()
                    checkInButton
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
        .refreshable { await inbox.load() }
        .toolbar(.hidden, for: .navigationBar)
        .sensoryFeedback(.success, trigger: checkInTick)
    }

    @ViewBuilder private var checkInButton: some View {
        let remaining = inbox.communitiesToCheckIn.count
        Button {
            Task {
                await inbox.checkInToAll()
                checkInTick += 1
            }
        } label: {
            HStack(spacing: 6) {
                if inbox.isCheckingIn { ProgressView().controlSize(.small).tint(.white) }
                Text(remaining == 0 && !inbox.communities.isEmpty ? "Checked in ✓" : "Check in to all (\(remaining))")
            }
            .font(.subheadline.weight(.bold))
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(Theme.purple.opacity(remaining == 0 ? 0.45 : 1), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(remaining == 0 || inbox.isCheckingIn)
        .animation(.snappy, value: remaining)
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
