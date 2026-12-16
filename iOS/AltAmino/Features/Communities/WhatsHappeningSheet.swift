import AltAminoCore
import SwiftUI

/// Amino's "What's happening now!" from the Online button: who's online, coloured cards for what
/// members are doing (chatting, reading posts, browsing…) that open the full list, then the
/// community's leaders and curators with Follow.
struct WhatsHappeningSheet: View {
    @Environment(AminoSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let board: ActivityBoard
    let community: Community
    let theme: CommunityTheme
    let open: (UserProfile) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    onlineSection
                    ForEach(board.activities) { activity in
                        NavigationLink(value: activity.kind) { ActivityCard(activity: activity) }
                            .buttonStyle(PressableStyle())
                    }
                    if board.state == .loaded && board.activities.isEmpty && (board.online?.count ?? 0) == 0 {
                        Text("It's quiet right now.")
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.secondaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 20)
                    }
                    membersSection
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .overlay { if board.state.isLoading && board.online == nil { ProgressView() } }
            .navigationTitle("")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Label("What's happening now!", systemImage: "bolt.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.system(size: 18, weight: .heavy))
                        .foregroundStyle(.white)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 14, weight: .bold))
                            .frame(width: 30, height: 30)
                            .background(.white.opacity(0.12), in: Circle())
                    }
                    .accessibilityLabel("Close")
                }
            }
            .navigationDestination(for: CommunityActivity.Kind.self) { kind in
                ActivityPeopleList(board: board, kind: kind, open: open)
            }
            .background(Color(hex: "#1C1C21"))
        }
        .environment(\.colorScheme, .dark)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task { await board.load() }
    }

    @ViewBuilder private var onlineSection: some View {
        let online = board.online
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Circle().fill(Color(hex: "#2ECC71")).frame(width: 8, height: 8)
                Text("Members online (\(online?.count ?? 0))").font(.system(size: 16, weight: .bold))
                Spacer()
                if (online?.count ?? 0) > 0 {
                    NavigationLink("See All", value: CommunityActivity.Kind.online)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            if let people = online?.people, !people.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 14) {
                        ForEach(people, id: \.uid) { person in
                            Button { open(person) } label: {
                                VStack(spacing: 4) {
                                    Avatar(user: person, size: 52)
                                        .overlay(alignment: .topTrailing) {
                                            Circle().fill(Color(hex: "#2ECC71")).frame(width: 12, height: 12)
                                                .overlay(Circle().strokeBorder(Color(hex: "#1C1C21"), lineWidth: 2))
                                        }
                                    NameText(user: person, font: .system(size: 11, weight: .semibold))
                                        .frame(width: 62)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(.top, 6)
    }

    @ViewBuilder private var membersSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("All Members (\(community.membersCount.formatted()))", systemImage: "person.2.fill")
                .font(.system(size: 16, weight: .bold))
                .padding(.top, 10)
            if let leaders = board.leaders, !leaders.people.isEmpty {
                staffGroup("Leaders", leaders.people)
            }
            if let curators = board.curators, !curators.people.isEmpty {
                staffGroup("Curators", curators.people)
            }
        }
    }

    private func staffGroup(_ title: String, _ people: [UserProfile]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(Theme.secondaryText)
                .padding(.top, 6)
            ForEach(people, id: \.uid) { person in
                HStack(spacing: 12) {
                    Button { open(person) } label: {
                        HStack(spacing: 12) {
                            Avatar(user: person, size: 46)
                            NameText(user: person, font: .system(size: 16, weight: .semibold))
                            LevelBadge(level: person.level, size: 9)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if person.uid != session.uid {
                        let following = person.isFollowing || board.followed.contains(person.uid)
                        Button { Task { await board.follow(person.uid) } } label: {
                            Text(following ? "FOLLOWING" : "FOLLOW")
                                .font(.system(size: 11, weight: .heavy))
                                .foregroundStyle(following ? .white.opacity(0.7) : .white)
                                .padding(.horizontal, 12)
                                .frame(height: 28)
                                .background(following ? AnyShapeStyle(.white.opacity(0.12)) : AnyShapeStyle(Color(hex: "#1FAE8C")), in: Capsule())
                        }
                        .buttonStyle(PressableStyle())
                        .disabled(following)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}

/// One thing members are doing, as a coloured card: how many, what, and their faces.
private struct ActivityCard: View {
    let activity: CommunityActivity

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                Text("\(activity.count)").font(.system(size: 30, weight: .heavy))
                Text(activity.count == 1 ? "Member" : "Members").font(.system(size: 12, weight: .semibold))
            }
            .frame(width: 84, height: 84)
            .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(6)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(activity.kind.title, systemImage: symbol)
                        .font(.system(size: 17, weight: .heavy))
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 15, weight: .bold))
                }
                HStack(spacing: -8) {
                    ForEach(activity.people.prefix(10), id: \.uid) { person in
                        Avatar(user: person, size: 28)
                            .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1))
                    }
                }
            }
            .padding(.horizontal, 10)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch activity.kind {
        case .chatting: "bubble.left.and.bubble.right.fill"
        case .liveChatting: "waveform"
        case .readingPosts: "doc.text.fill"
        case .browsing: "eye.fill"
        case .playingQuizzes: "questionmark.circle.fill"
        case .takingPolls: "chart.bar.fill"
        case .voting: "heart.fill"
        case .commenting: "text.bubble.fill"
        case .online: "circle.fill"
        }
    }

    private var colors: [Color] {
        switch activity.kind {
        case .chatting: [Color(hex: "#2E7CF6"), Color(hex: "#1747B5")]
        case .readingPosts: [Color(hex: "#3CC2B0"), Color(hex: "#1E8F85")]
        case .browsing: [Color(hex: "#E055A8"), Color(hex: "#B23683")]
        case .liveChatting: [Color(hex: "#F5813A"), Color(hex: "#C2541B")]
        default: [Color(hex: "#8A5CF0"), Color(hex: "#5B34B8")]
        }
    }
}

/// Everyone doing one thing right now.
private struct ActivityPeopleList: View {
    let board: ActivityBoard
    let kind: CommunityActivity.Kind
    let open: (UserProfile) -> Void

    @State private var people: [UserProfile] = []
    @State private var state: LoadState = .idle

    var body: some View {
        List(people, id: \.uid) { person in
            Button { open(person) } label: {
                HStack(spacing: 12) {
                    Avatar(user: person, size: 42)
                    NameText(user: person, font: .system(size: 16, weight: .semibold))
                    LevelBadge(level: person.level, size: 9)
                }
            }
            .buttonStyle(.plain)
            .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .overlay { if people.isEmpty { PageStatus(state: state, empty: "No one right now.") } }
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            state = .loading
            do {
                people = try await board.everyone(kind)
                state = .loaded
            } catch {
                state = .failed(.wrap(error))
            }
        }
    }
}
