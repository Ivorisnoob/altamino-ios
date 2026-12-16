import AminoKit
import Foundation
import Observation

/// All of the user's chats: one live ChatList per community plus global chats, the joined
/// communities, a merged "Recent" list and unread counts per community.
@MainActor
@Observable
public final class ChatInbox {
    public private(set) var communities: [Community] = []
    public private(set) var state: LoadState = .idle
    /// Communities checked in to today (as far as this device knows).
    public private(set) var checkedInToday: Set<Int> = []
    public private(set) var isCheckingIn = false

    @ObservationIgnored private let session: AminoSession
    @ObservationIgnored private var lists: [Int: ChatList] = [:]

    public init(session: AminoSession) {
        self.session = session
        checkedInToday = Self.loadCheckIns()
    }

    /// The chat list of one community (0 = global chats), created on first use.
    public func list(for ndcId: Int) -> ChatList {
        if let list = lists[ndcId] { return list }
        let list = session.chatList(ndcId: ndcId)
        lists[ndcId] = list
        return list
    }

    /// Every chat from every community, most recently active first.
    public var recent: [ChatThread] {
        lists.values.flatMap(\.threads).sorted { ($0.latestActivityTime ?? .distantPast) > ($1.latestActivityTime ?? .distantPast) }
    }

    public func unreadCount(_ ndcId: Int) -> Int {
        lists[ndcId]?.threads.reduce(0) { $0 + ($1.hasUnread ? 1 : 0) } ?? 0
    }

    public var totalUnread: Int { lists.keys.reduce(0) { $0 + unreadCount($1) } }

    public func community(_ ndcId: Int) -> Community? { communities.first { $0.ndcId == ndcId } }

    /// Loads the communities, then every chat list at once.
    public func load() async {
        guard !state.isLoading else { return }
        state = .loading
        if communities.isEmpty, let cached = await session.client.cachedJoinedCommunities() {
            communities = cached
        }
        do {
            communities = try await session.client.joinedCommunities()
            state = .loaded
        } catch {
            state = .failed(.wrap(error))
            return
        }
        let ids = [0] + communities.map(\.ndcId)
        await withTaskGroup(of: Void.self) { group in
            for id in ids {
                let list = list(for: id)
                group.addTask { await list.load() }
            }
        }
    }

    public func isJoined(_ ndcId: Int) -> Bool { communities.contains { $0.ndcId == ndcId } }

    /// Joins a community and adds it to the list.
    public func join(_ community: Community) async throws {
        try await session.client.joinCommunity(community.ndcId)
        if !isJoined(community.ndcId) { communities.append(community) }
        Task { await list(for: community.ndcId).load() }
    }

    public func leave(_ ndcId: Int) async throws {
        try await session.client.leaveCommunity(ndcId)
        communities.removeAll { $0.ndcId == ndcId }
        lists[ndcId] = nil
    }

    // MARK: Check-in

    public var communitiesToCheckIn: [Community] { communities.filter { !checkedInToday.contains($0.ndcId) } }

    public func hasCheckedIn(_ ndcId: Int) -> Bool { checkedInToday.contains(ndcId) }

    /// Checks in to one community. True when you're checked in there today.
    @discardableResult
    public func checkIn(_ ndcId: Int) async -> Bool {
        guard !checkedInToday.contains(ndcId) else { return true }
        do {
            _ = try await session.client.checkIn(ndcId: ndcId)
            checkedInToday.insert(ndcId)
            Self.saveCheckIns(checkedInToday)
            return true
        } catch {
            return false
        }
    }

    /// Checks in to every community not yet checked in today.
    public func checkInToAll() async {
        guard !isCheckingIn else { return }
        isCheckingIn = true
        defer { isCheckingIn = false }
        let client = session.client
        await withTaskGroup(of: (Int, Bool).self) { group in
            for community in communitiesToCheckIn {
                group.addTask {
                    do {
                        _ = try await client.checkIn(ndcId: community.ndcId)
                        return (community.ndcId, true)
                    } catch {
                        return (community.ndcId, false)
                    }
                }
            }
            for await (ndcId, done) in group where done {
                checkedInToday.insert(ndcId)
            }
        }
        Self.saveCheckIns(checkedInToday)
    }

    private static let checkInKey = "checkIns"

    private static func today() -> String {
        Date().formatted(.iso8601.year().month().day())
    }

    private static func loadCheckIns() -> Set<Int> {
        guard let saved = UserDefaults.standard.dictionary(forKey: checkInKey),
              saved["day"] as? String == today(), let ids = saved["ids"] as? [Int] else { return [] }
        return Set(ids)
    }

    private static func saveCheckIns(_ ids: Set<Int>) {
        UserDefaults.standard.set(["day": today(), "ids": Array(ids)], forKey: checkInKey)
    }
}
