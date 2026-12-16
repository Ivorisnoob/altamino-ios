import Foundation

/// A page a community can put on its front page tabs or in its side menu. The server names them
/// with ids like "featured-default" or "post-latest-feed" (configuration.appearance).
public enum CommunityPage: Hashable, Sendable {
    case guidelines, featured, latest, publicChats, leaderboards, following, myChats, catalog
    case other(String)

    public init(id: String) {
        switch id {
        case "guidelines": self = .guidelines
        case "post-latest-feed": self = .latest
        case "chat-public-chats": self = .publicChats
        case "post-following-feed": self = .following
        case "chat-default": self = .myChats
        default:
            if id.hasPrefix("featured") { self = .featured }
            else if id.hasPrefix("leaderboards") { self = .leaderboards }
            else if id.hasPrefix("catalog") { self = .catalog }
            else { self = .other(id) }
        }
    }

    public var title: String {
        switch self {
        case .guidelines: "Guidelines"
        case .featured: "Featured"
        case .latest: "Latest Feed"
        case .publicChats: "Public Chatrooms"
        case .leaderboards: "Leaderboards"
        case .following: "Following Feed"
        case .myChats: "My Chats"
        case .catalog: "Wiki"
        case .other(let id): id
        }
    }

    /// Pages this app can show.
    public var isKnown: Bool { if case .other = self { false } else { true } }
}

/// How a community lays out its front page and side menu, and which leaderboards it has.
public struct CommunityLayout: Sendable, Hashable {
    public var homeTabs: [CommunityPage]
    public var startTab: CommunityPage
    /// The side menu's main rows.
    public var menu: [CommunityPage]
    /// The side menu's "See More" rows.
    public var moreMenu: [CommunityPage]
    public var leaderboards: [LeaderboardKind]

    /// Amino's defaults, for communities that never changed theirs.
    public static let standard = CommunityLayout(
        homeTabs: [.guidelines, .featured, .latest, .publicChats, .leaderboards, .following],
        startTab: .featured,
        menu: [.guidelines, .myChats, .publicChats, .catalog],
        moreMenu: [.leaderboards, .featured, .latest, .following],
        leaderboards: LeaderboardKind.allCases)

    init(homeTabs: [CommunityPage], startTab: CommunityPage, menu: [CommunityPage], moreMenu: [CommunityPage], leaderboards: [LeaderboardKind]) {
        self.homeTabs = homeTabs
        self.startTab = startTab
        self.menu = menu
        self.moreMenu = moreMenu
        self.leaderboards = leaderboards
    }

    init(configuration c: JSONObject) {
        let standard = Self.standard
        let appearance = c.object("appearance")
        let home = appearance?.object("homePage")?.list("navigation", of: NavigationItem.self) ?? []
        let side = appearance?.object("leftSidePanel")?.object("navigation")
        let tabs = home.map { CommunityPage(id: $0.id) }.filter(\.isKnown)
        let homeTabs = tabs.isEmpty ? standard.homeTabs : tabs
        self.homeTabs = homeTabs
        let start = home.first { $0.isStartPage }.map { CommunityPage(id: $0.id) }
        startTab = start.flatMap { homeTabs.contains($0) ? $0 : nil } ?? (homeTabs.contains(.featured) ? .featured : homeTabs[0])
        let level1 = (side?.list("level1", of: NavigationItem.self) ?? []).map { CommunityPage(id: $0.id) }.filter(\.isKnown)
        let level2 = (side?.list("level2", of: NavigationItem.self) ?? []).map { CommunityPage(id: $0.id) }.filter(\.isKnown)
        let menu = level1.isEmpty ? standard.menu : level1
        self.menu = menu
        moreMenu = (level2.isEmpty ? standard.moreMenu : level2).filter { !menu.contains($0) }
        let ranking = c.object("module")?.object("ranking")
        let boards = (ranking?.list("leaderboardList", of: LeaderboardItem.self) ?? [])
            .filter(\.enabled).compactMap { LeaderboardKind(rawValue: $0.type) }
        leaderboards = (ranking?.bool("enabled") == false) ? [] : (boards.isEmpty ? standard.leaderboards : boards)
    }

    private struct NavigationItem: Decodable {
        let id: String
        let isStartPage: Bool
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            guard let id = c.nonEmptyString("id") else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "navigation item without id"))
            }
            self.id = id
            isStartPage = c.bool("isStartPage") ?? false
        }
    }

    private struct LeaderboardItem: Decodable {
        let type: Int
        let enabled: Bool
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            type = c.int("type") ?? 0
            enabled = c.bool("enabled") ?? true
        }
    }
}

/// The community leaderboards (the server's rankingType).
public enum LeaderboardKind: Int, Sendable, Hashable, CaseIterable, Identifiable {
    case activeToday = 1, activeThisWeek = 2, hallOfFame = 3, checkIn = 4, quizzes = 5

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .activeToday, .activeThisWeek: "Most Active"
        case .hallOfFame: "Hall of Fame"
        case .checkIn: "Check-In"
        case .quizzes: "Quizzes"
        }
    }

    public var subtitle: String {
        switch self {
        case .activeToday: "Last 24 Hrs"
        case .activeThisWeek: "Last 7 Days"
        case .hallOfFame: "All Time"
        case .checkIn: "Streaks"
        case .quizzes: "All Time"
        }
    }

    public var explanation: String {
        switch self {
        case .activeToday, .activeThisWeek: "Ranked by time spent."
        case .hallOfFame: "Ranked by reputation."
        case .checkIn: "Ranked by check-in streak."
        case .quizzes: "Ranked by quiz score."
        }
    }
}

/// Someone on a leaderboard.
public struct RankedMember: Sendable, Hashable, Identifiable, Decodable {
    public var profile: UserProfile
    /// Time spent in the community, in seconds, for the board shown.
    public var activeSeconds: Int

    public var id: String { profile.uid }

    public init(from decoder: Decoder) throws {
        profile = try UserProfile(from: decoder)
        let c = try decoder.container(keyedBy: AnyKey.self)
        activeSeconds = c.int("activeTime") ?? 0
    }
}

/// A post on a community's Featured page. Pinned ones are the short rows at the top.
public struct FeaturedPost: Sendable, Hashable, Identifiable, Decodable {
    public var post: Post
    public var isPinned: Bool

    public var id: String { post.id }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let post = c.value("refObject", Post.self) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "featured entry without a post"))
        }
        self.post = post
        isPinned = c.object("refObject")?.object("extensions")?.int("featuredType") == 2
    }
}

/// What members are doing right now (the server's live layer).
public struct CommunityActivity: Sendable, Hashable, Identifiable, Decodable {
    public enum Kind: String, Sendable, Hashable {
        case online = "online-members"
        case chatting = "users-chatting"
        case liveChatting = "users-live-chatting"
        case readingPosts = "users-browsing-blogs"
        case browsing = "users-browsing-pages"
        case playingQuizzes = "users-playing-quizzes"
        case takingPolls = "users-polling-polls"
        case voting = "users-voting-blogs"
        case commenting = "users-commenting-blogs"

        public var title: String {
            switch self {
            case .online: "Members online"
            case .chatting: "Chatting"
            case .liveChatting: "In live chats"
            case .readingPosts: "Reading posts"
            case .browsing: "Browsing"
            case .playingQuizzes: "Playing quizzes"
            case .takingPolls: "Taking polls"
            case .voting: "Liking posts"
            case .commenting: "Commenting"
            }
        }

        public func topic(ndcId: Int) -> String { "ndtopic:x\(ndcId):\(rawValue)" }
    }

    public var kind: Kind
    public var count: Int
    public var people: [UserProfile]

    public var id: Kind { kind }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        let topic = c.string("topic") ?? ""
        guard let kind = Kind(rawValue: String(topic.split(separator: ":").last ?? "")) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "unknown topic \(topic)"))
        }
        self.kind = kind
        people = c.list("userProfileList", of: UserProfile.self)
        count = max(c.int("userProfileCount") ?? 0, people.count)
    }
}

/// A list of members with the total count (leaders, curators, everyone).
public struct MemberPage: Sendable, Decodable {
    public var count: Int
    public var people: [UserProfile]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        people = c.list("userProfileList", of: UserProfile.self)
        count = max(c.int("userProfileCount") ?? 0, people.count)
    }
}

/// A chat that's live right now somewhere, with the community it's in.
public struct LiveNowChat: Sendable, Hashable, Identifiable {
    public var thread: ChatThread
    public var community: Community?
    public var id: String { thread.id }
}

/// Discover's "Live now" feed: chats with the communities they belong to.
struct LiveNowPage: Decodable {
    let chats: [LiveNowChat]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        let threads = c.list("threadList", of: ChatThread.self)
        let communities = c.value("communityInfoMapping", [String: LossyCommunity].self) ?? [:]
        chats = threads.map { LiveNowChat(thread: $0, community: communities[String($0.ndcId)]?.community) }
    }

    private struct LossyCommunity: Decodable {
        let community: Community?
        init(from decoder: Decoder) throws { community = try? Community(from: decoder) }
    }
}

/// One row of the Discover page, as the server lays it out.
struct DiscoverModule: Decodable {
    let type: String
    let dataURL: String

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        type = c.string("moduleType") ?? ""
        dataURL = c.string("dataUrl") ?? ""
    }
}

struct CommunityGuideline: Decodable {
    let content: String
    init(from decoder: Decoder) throws {
        content = (try decoder.container(keyedBy: AnyKey.self)).string("content") ?? ""
    }
}
