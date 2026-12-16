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
    /// Comments on the user's wall.
    public var wallCount: Int
    /// Days in a row the user checked in to this community.
    public var checkInStreak: Int
    /// Bit 1: you follow them. Bit 2: they follow you.
    public var followingStatus: Int
    public var onlineStatus: Int
    public var isVerified: Bool
    public var createdTime: Date?
    public var media: [MediaItem]
    public var titles: [CustomTitle]
    /// The profile background (extensions.style.backgroundMediaList).
    public var background: URL?
    /// AltAmino name colour: one colour, or two for a left-to-right gradient. Nil means the default.
    public var nameStyle: NameStyle?
    /// AltAmino profile effect (floating particles or an animation) shown on the profile.
    public var profileEffect: ProfileEffect?
    /// The store frame drawn around the avatar.
    public var avatarFrame: AvatarFrame?

    public var id: String { uid }
    public var isOnline: Bool { onlineStatus == 1 }
    public var isFollowing: Bool { followingStatus & 1 != 0 }
    public var followsYou: Bool { followingStatus & 2 != 0 }

    public enum Role: Int, Sendable {
        case leader = 100, curator = 101, agent = 102
    }

    public var communityRole: Role? { ndcId == 0 ? nil : Role(rawValue: role) }

    /// Picked by the user (presets are free, custom colours need Amino+) or given by a community title.
    public struct NameStyle: Sendable, Hashable, Decodable {
        /// "#RRGGBB", one or two of them.
        public var colors: [String]
        /// "preset", "plus", "community" or "title".
        public var source: String?

        public var isGradient: Bool { colors.count > 1 }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            let colors = (c.value("colors", [String].self) ?? []).filter { $0.hasPrefix("#") && $0.count == 7 }
            guard !colors.isEmpty else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "name style without colours"))
            }
            self.colors = Array(colors.prefix(2))
            source = c.nonEmptyString("source")
        }
    }

    public struct ProfileEffect: Sendable, Hashable, Decodable {
        /// A built-in effect ("confetti", "snow", "sakura", "hearts", "stars", "embers", "bubbles",
        /// "sparkles", "aurora", "pixels") or a store animation id.
        public var effectId: String
        /// Set for store animations.
        public var animationURL: URL?

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            guard let id = c.nonEmptyString("effectId") else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "effect without id"))
            }
            effectId = id
            animationURL = c.string("kind") == "animation" ? c.url("url") : nil
        }
    }

    /// An avatar frame. Its zip holds config.json and the frame image (PNG, GIF or WebP, animated or not).
    public struct AvatarFrame: Sendable, Hashable, Decodable {
        public var frameId: String
        public var version: Int
        public var resourceURL: URL
        public var name: String?

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            guard let id = c.nonEmptyString("frameId"), let url = c.url("resourceUrl") else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "frame without id or zip"))
            }
            frameId = id
            version = c.int("version") ?? 1
            resourceURL = url
            name = c.nonEmptyString("name")
        }
    }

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
        wallCount = 0
        checkInStreak = 0
        followingStatus = 0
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
        wallCount = c.int("commentsCount") ?? 0
        checkInStreak = c.int("consecutiveCheckInDays") ?? 0
        followingStatus = c.int("followingStatus") ?? 0
        onlineStatus = c.int("onlineStatus") ?? 0
        isVerified = c.bool("isNicknameVerified") ?? false
        createdTime = c.date("createdTime")
        media = c.media("mediaList")
        let extensions = c.object("extensions")
        titles = extensions?.list("customTitles", of: CustomTitle.self) ?? []
        background = extensions?.object("style")?.media("backgroundMediaList").first { $0.url != nil }?.url
        nameStyle = extensions?.value("altaminoNameStyle", NameStyle.self)
        profileEffect = extensions?.value("altaminoProfileEffect", ProfileEffect.self)
        avatarFrame = c.value("avatarFrame", AvatarFrame.self)
    }

    // Identity is the user in a community; a fresher copy of the same profile replaces the old one.
    public static func == (a: Self, b: Self) -> Bool { a.uid == b.uid && a.ndcId == b.ndcId && a.nickname == b.nickname && a.icon == b.icon && a.nameStyle == b.nameStyle && a.avatarFrame == b.avatarFrame }
    public func hash(into h: inout Hasher) { h.combine(uid); h.combine(ndcId) }
}
