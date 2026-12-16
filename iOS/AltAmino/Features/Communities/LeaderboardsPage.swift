import AltAminoCore
import SwiftUI

/// Amino's leaderboards: the boards as buttons, the top three on a podium, then everyone else
/// with their rank.
struct LeaderboardsPage: View {
    @Environment(\.navigator) private var navigator
    let board: Leaderboard
    let theme: CommunityTheme

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                chips
                Text(board.kind.explanation)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
                podium
            }
            .padding(.top, 12)
            .padding(.bottom, 16)
            .background(
                LinearGradient(colors: [theme.accent.opacity(0.55), Color(hex: "#5B4B8A").opacity(0.6), Theme.background],
                               startPoint: .top, endPoint: .bottom)
            )

            LazyVStack(spacing: 0) {
                ForEach(Array(board.rows.dropFirst(3).enumerated()), id: \.element.id) { offset, row in
                    Button { open(row.profile) } label: { rankRow(row, rank: offset + 4) }
                        .buttonStyle(RowPressStyle())
                }
            }
            if board.rows.isEmpty { PageStatus(state: board.state, empty: "No one's on this board yet.") }
        }
        .task { if board.state == .idle { await board.show() } }
    }

    private var chips: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(board.kinds) { kind in
                let picked = kind == board.kind
                Button { Task { await board.show(kind) } } label: {
                    VStack(spacing: 0) {
                        Text(kind.title).font(.system(size: 13, weight: .heavy))
                        Text(kind.subtitle).font(.system(size: 9, weight: .semibold)).opacity(0.75)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(picked ? theme.deep : .white)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(picked ? AnyShapeStyle(.white.opacity(0.92)) : AnyShapeStyle(.black.opacity(0.3)),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(PressableStyle())
                .accessibilityAddTraits(picked ? .isSelected : [])
            }
        }
        .padding(.horizontal, 12)
    }

    @ViewBuilder private var podium: some View {
        let top = Array(board.rows.prefix(3))
        if !top.isEmpty {
            HStack(alignment: .bottom, spacing: 6) {
                if top.count > 1 { seat(top[1], rank: 2) } else { Spacer().frame(maxWidth: .infinity) }
                seat(top[0], rank: 1).padding(.bottom, 22)
                if top.count > 2 { seat(top[2], rank: 3) } else { Spacer().frame(maxWidth: .infinity) }
            }
            .padding(.horizontal, 10)
        }
    }

    private func seat(_ row: RankedMember, rank: Int) -> some View {
        let size: CGFloat = rank == 1 ? 86 : 70
        return Button { open(row.profile) } label: {
            VStack(spacing: 6) {
                Avatar(user: row.profile, size: size)
                    .overlay(alignment: .bottom) {
                        Text("\(rank)")
                            .font(.system(size: 15, weight: .black))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(medal(rank), in: Circle())
                            .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                            .offset(y: 12)
                    }
                    .padding(.bottom, 10)
                NameText(user: row.profile, font: .system(size: 14, weight: .heavy))
                    .frame(maxWidth: 110)
                LevelBadge(level: row.profile.level, size: 10)
                Text(value(row))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Number \(rank), \(row.profile.nickname), \(value(row))")
    }

    private func rankRow(_ row: RankedMember, rank: Int) -> some View {
        HStack(spacing: 12) {
            Text("\(rank)")
                .font(.system(size: 17, weight: .heavy).monospacedDigit())
                .frame(width: 30)
            Avatar(user: row.profile, size: 44)
            NameText(user: row.profile, font: .system(size: 15, weight: .bold))
            LevelBadge(level: row.profile.level, size: 9)
            Spacer(minLength: 4)
            Text(value(row))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.secondaryText)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// What the board ranks by, as Amino writes it.
    private func value(_ row: RankedMember) -> String {
        switch board.kind {
        case .activeToday, .activeThisWeek:
            let minutes = row.activeSeconds / 60
            return minutes < 5 ? "\(minutes) Mins" : "\(minutes / 5 * 5)+ Mins"
        case .hallOfFame: return "\(row.profile.reputation.formatted()) Rep"
        case .checkIn: return "\(row.profile.checkInStreak) Day\(row.profile.checkInStreak == 1 ? "" : "s")"
        case .quizzes: return ""
        }
    }

    private func medal(_ rank: Int) -> LinearGradient {
        switch rank {
        case 1: Theme.gold
        case 2: LinearGradient(colors: [Color(hex: "#E8EDF2"), Color(hex: "#9AA5B1")], startPoint: .top, endPoint: .bottom)
        default: LinearGradient(colors: [Color(hex: "#F0B27A"), Color(hex: "#B9733A")], startPoint: .top, endPoint: .bottom)
        }
    }

    private func open(_ person: UserProfile) {
        navigator.push(ProfileRoute(uid: person.uid, ndcId: board.ndcId, preview: person))
    }
}
