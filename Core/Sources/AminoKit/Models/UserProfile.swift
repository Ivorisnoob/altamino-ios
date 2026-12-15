import Foundation

/// A user as seen in one community (ndcId > 0) or globally (ndcId 0).
public struct UserProfile: Sendable, Hashable, Identifiable, Decodable {
    public let uid: String
    public var ndcId: Int
    public var nickname: String
    public var icon: URL?
    public var aminoId: String?
    public var bio: String
    public var level: Int
    public var reputation: Int
    /// Community role: 100 leader, 101 curator, 102 agent.
    public var role: Int
    public var followersCount: Int
    public var followingCount: Int
    public var postsCount: Int
    public var onlineStatus: Int
    public var isVerified: Bool
    public var createdTime: Date?
    public var media: [MediaItem]
    public var titles: [CustomTitle]
    /// The profile background (extensions.style.backgroundMediaList).
    public var background: URL?

    public var id: String { uid }
    public var isOnline: Bool { onlineStatus == 1 }

    public enum Role: Int, Sendable {
        case leader = 100, curator = 101, agent = 102
    }

    public var communityRole: Role? { ndcId == 0 ? nil : Role(rawValue: role) }

    public struct CustomTitle: Sendable, Hashable, Decodable {
        public var title: String
        public var color: String?

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            guard let title = c.nonEmptyString("title") else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "title without text"))
            }
            self.title = title
            color = c.nonEmptyString("color")
        }
    }

    public init(uid: String, nickname: String, icon: URL? = nil, ndcId: Int = 0) {
        self.uid = uid
        self.ndcId = ndcId
        self.nickname = nickname
        self.icon = icon
        bio = ""
        level = 0
        reputation = 0
        role = 0
        followersCount = 0
        followingCount = 0
        postsCount = 0
        onlineStatus = 0
        isVerified = false
        media = []
        titles = []
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let uid = c.nonEmptyString("uid") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "profile without uid"))
        }
        self.uid = uid
        ndcId = c.int("ndcId") ?? 0
        nickname = c.string("nickname") ?? ""
        icon = c.url("icon")
        aminoId = c.nonEmptyString("aminoId")
        bio = c.string("content") ?? ""
        level = c.int("level") ?? 0
        reputation = c.int("reputation") ?? 0
        role = c.int("role") ?? 0
        followersCount = c.int("membersCount") ?? 0
        followingCount = c.int("joinedCount") ?? 0
        postsCount = (c.int("blogsCount") ?? 0) + (c.int("postsCount") ?? 0)
        onlineStatus = c.int("onlineStatus") ?? 0
        isVerified = c.bool("isNicknameVerified") ?? false
        createdTime = c.date("createdTime")
        media = c.media("mediaList")
        let extensions = c.object("extensions")
        titles = extensions?.list("customTitles", of: CustomTitle.self) ?? []
        background = extensions?.object("style")?.media("backgroundMediaList").first { $0.url != nil }?.url
    }

    // Identity is the user in a community; a fresher copy of the same profile replaces the old one.
    public static func == (a: Self, b: Self) -> Bool { a.uid == b.uid && a.ndcId == b.ndcId && a.nickname == b.nickname && a.icon == b.icon }
    public func hash(into h: inout Hasher) { h.combine(uid); h.combine(ndcId) }
}
