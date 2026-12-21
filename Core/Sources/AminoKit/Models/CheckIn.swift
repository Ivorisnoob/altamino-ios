import Foundation

/// What a check-in gave you: the coins (only the day's first check-in anywhere pays them), the
/// reputation, your streak here, and whether today's Lucky Draw is still open.
public struct CheckInResult: Sendable, Hashable, Decodable {
    public var ndcId = 0
    public var claimedCoins: Int
    public var reputation: Int
    public var streak: Int
    /// nil when the server didn't say.
    public var canPlayLuckyDraw: Bool?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        claimedCoins = Int((c.double("claimedCoins") ?? 0).rounded())
        reputation = (c.int("earnedReputationPoint") ?? 0) + (c.int("additionalReputationPoint") ?? 0)
        streak = c.int("consecutiveCheckInDays") ?? 0
        canPlayLuckyDraw = c.bool("canPlayLottery")
    }
}

/// Where you stand today in one community: checked in or not, and the Lucky Draw.
public struct CheckInStatus: Sendable, Hashable, Decodable {
    public var hasCheckedInToday: Bool
    public var streak: Int
    public var canPlayLuckyDraw: Bool?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        hasCheckedInToday = c.bool("hasCheckInToday") ?? false
        streak = c.int("consecutiveCheckInDays") ?? 0
        canPlayLuckyDraw = c.bool("canPlayLottery")
    }
}

/// The Lucky Draw's prize.
public struct LuckyDrawResult: Sendable, Hashable, Decodable {
    public var coins: Int

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        coins = c.object("lotteryLog")?.int("awardValue") ?? 0
    }
}
