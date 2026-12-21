import AminoKit
import Foundation
import Observation

/// Today's check-ins across your communities, and the Lucky Draw they unlock. The server works in
/// UTC days, so "today" here is the UTC date too.
@MainActor
@Observable
public final class DailyCheckIn {
    public enum LuckyDraw: Sendable, Equatable {
        /// Not asked yet today.
        case unknown
        /// Open: you've checked in and haven't played.
        case available
        case played
    }

    /// The Lucky Draw waiting to be shown, with what the check-in that opened it gave you.
    public struct Offer: Identifiable, Sendable {
        public let id = UUID()
        public let ndcId: Int
        /// How many communities that check-in covered (more than one for "Check in to all").
        public var communities: Int
        public var coins: Int
        public var reputation: Int
        /// The streak in that community; nil after checking in to several.
        public var streak: Int?
    }

    /// Communities checked in to today (as far as this device knows).
    public private(set) var checkedInToday: Set<Int> = []
    public private(set) var isCheckingIn = false
    public private(set) var luckyDraw: LuckyDraw = .unknown
    /// Set when a check-in opens the Lucky Draw; the app shows it, then clears it.
    public var offer: Offer?

    @ObservationIgnored private let session: AminoSession

    init(session: AminoSession) {
        self.session = session
        checkedInToday = Self.loadCheckIns()
        if UserDefaults.standard.string(forKey: Self.playedKey) == Self.today() { luckyDraw = .played }
    }

    public func hasCheckedIn(_ ndcId: Int) -> Bool { checkedInToday.contains(ndcId) }

    public func remaining(in communities: [Community]) -> [Community] {
        communities.filter { !checkedInToday.contains($0.ndcId) }
    }

    /// Checks in to one community. True when you're checked in there today.
    @discardableResult
    public func checkIn(_ ndcId: Int) async -> Bool {
        guard !checkedInToday.contains(ndcId) else { return true }
        do {
            let result = try await session.client.checkIn(ndcId: ndcId)
            markCheckedIn([ndcId])
            if let result {
                apply([result])
                if result.claimedCoins > 0 { await session.refreshWallet() }
            }
            return true
        } catch {
            return false
        }
    }

    /// Checks in to every community not yet checked in today.
    public func checkInToAll(_ communities: [Community]) async {
        guard !isCheckingIn else { return }
        isCheckingIn = true
        defer { isCheckingIn = false }
        let client = session.client
        var done: [Int] = []
        var results: [CheckInResult] = []
        await withTaskGroup(of: (Int, CheckInResult?, Bool).self) { group in
            for community in remaining(in: communities) {
                group.addTask {
                    do {
                        return (community.ndcId, try await client.checkIn(ndcId: community.ndcId), true)
                    } catch {
                        return (community.ndcId, nil, false)
                    }
                }
            }
            for await (ndcId, result, ok) in group where ok {
                done.append(ndcId)
                if let result { results.append(result) }
            }
        }
        markCheckedIn(done)
        apply(results)
        if results.contains(where: { $0.claimedCoins > 0 }) { await session.refreshWallet() }
    }

    /// Asks the server about today's Lucky Draw, when this device doesn't know yet.
    public func refreshLuckyDraw(ndcId: Int) async {
        guard luckyDraw == .unknown, let status = try? await session.client.checkInStatus(ndcId: ndcId) else { return }
        if status.hasCheckedInToday { markCheckedIn([ndcId]) }
        switch status.canPlayLuckyDraw {
        case true?: luckyDraw = .available
        case false?: markPlayed()
        case nil: break
        }
    }

    /// Opens the Lucky Draw by hand (from a community's menu).
    public func offerLuckyDraw(ndcId: Int) {
        guard luckyDraw != .played, checkedInToday.contains(ndcId) else { return }
        offer = Offer(ndcId: ndcId, communities: 0, coins: 0, reputation: 0, streak: nil)
    }

    /// Plays it. Returns the coins won; throws with the server's reason when it's not open.
    public func playLuckyDraw(ndcId: Int) async throws -> Int {
        do {
            let result = try await session.client.playLuckyDraw(ndcId: ndcId)
            markPlayed()
            await session.refreshWallet()
            return result.coins
        } catch let error as AminoError where error.code == AminoClient.luckyDrawUnavailableCode {
            // Played already (maybe on another device), or no check-in there today.
            if checkedInToday.contains(ndcId) { markPlayed() }
            throw error
        }
    }

    // MARK: State

    private func apply(_ results: [CheckInResult]) {
        guard !results.isEmpty else { return }
        if results.contains(where: { $0.canPlayLuckyDraw == false }) && !results.contains(where: { $0.canPlayLuckyDraw == true }) {
            markPlayed()
            return
        }
        guard let open = results.first(where: { $0.canPlayLuckyDraw == true }), luckyDraw != .played else { return }
        luckyDraw = .available
        offer = Offer(ndcId: open.ndcId, communities: results.count,
                      coins: results.reduce(0) { $0 + $1.claimedCoins },
                      reputation: results.reduce(0) { $0 + $1.reputation },
                      streak: results.count == 1 ? open.streak : nil)
    }

    private func markCheckedIn(_ ids: [Int]) {
        guard !ids.isEmpty else { return }
        checkedInToday.formUnion(ids)
        UserDefaults.standard.set(["day": Self.today(), "ids": Array(checkedInToday)], forKey: Self.checkInKey)
    }

    private func markPlayed() {
        luckyDraw = .played
        UserDefaults.standard.set(Self.today(), forKey: Self.playedKey)
    }

    private static let checkInKey = "checkIns"
    private static let playedKey = "luckyDrawPlayed"

    /// The UTC date, as the server counts days.
    private static func today() -> String {
        Date().formatted(.iso8601.year().month().day())
    }

    private static func loadCheckIns() -> Set<Int> {
        guard let saved = UserDefaults.standard.dictionary(forKey: checkInKey),
              saved["day"] as? String == today(), let ids = saved["ids"] as? [Int] else { return [] }
        return Set(ids)
    }
}
