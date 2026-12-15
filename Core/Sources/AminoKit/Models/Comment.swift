import Foundation

/// A comment on a profile wall (or, later, a post).
public struct Comment: Sendable, Hashable, Identifiable, Decodable {
    public let commentId: String
    public var author: UserProfile?
    public var content: String
    public var media: [MediaItem]
    public var createdTime: Date
    /// Likes minus dislikes.
    public var votes: Int
    /// 1 if you liked it.
    public var myVote: Int
    public var repliesCount: Int

    public var id: String { commentId }
    public var isLiked: Bool { myVote == 1 }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let id = c.nonEmptyString("commentId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "comment without id"))
        }
        commentId = id
        author = c.value("author", UserProfile.self)
        content = c.string("content") ?? ""
        media = c.media("mediaList")
        createdTime = c.date("createdTime") ?? .distantPast
        votes = c.int("votesSum") ?? 0
        myVote = c.int("votedValue") ?? 0
        repliesCount = c.int("subcommentsCount") ?? 0
    }
}
