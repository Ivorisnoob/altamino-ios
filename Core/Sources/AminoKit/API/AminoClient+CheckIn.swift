import Foundation

extension AminoClient {
    /// The server's answer when you've already checked in somewhere today.
    static let alreadyCheckedInCode = 2601
    /// The server's answer when the Lucky Draw was played today or needs a check-in first.
    public static let luckyDrawUnavailableCode = 4400

    /// Checks in to a community for today. nil when you'd already checked in there.
    @discardableResult
    public func checkIn(ndcId: Int) async throws -> CheckInResult? {
        do {
            var result = try await perform(.whole("/x\(ndcId)/s/check-in", method: .post,
                                                  body: ["timezone": .int(TimeZone.current.secondsFromGMT() / 60)]) as Endpoint<CheckInResult>)
            result.ndcId = ndcId
            return result
        } catch let error as AminoError where error.code == Self.alreadyCheckedInCode {
            return nil
        }
    }

    /// Today's check-in and Lucky Draw state in one community (read-only).
    public func checkInStatus(ndcId: Int) async throws -> CheckInStatus {
        try await perform(.whole("/x\(ndcId)/s/community/general-check"))
    }

    /// Plays today's Lucky Draw. It needs a check-in in that community today, and the account
    /// gets one draw a day across all communities.
    public func playLuckyDraw(ndcId: Int) async throws -> LuckyDrawResult {
        try await perform(.whole("/x\(ndcId)/s/check-in/lottery", method: .post,
                                 body: ["timezone": .int(TimeZone.current.secondsFromGMT() / 60)]))
    }
}
