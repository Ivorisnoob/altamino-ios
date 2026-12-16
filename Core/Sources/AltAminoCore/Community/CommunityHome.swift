import AminoKit
import Foundation
import Observation

/// A community's front page: its full info and layout, the Featured page, guidelines, who's
/// online, and your own profile there (for the side menu). The other pages have their own models,
/// made here once so switching tabs keeps what they loaded.
@MainActor
@Observable
public final class CommunityHome {
    public let ndcId: Int
    public private(set) var community: Community
    public private(set) var state: LoadState = .idle
    public private(set) var featured: [FeaturedPost] = []
    public private(set) var featuredState: LoadState = .idle
    public private(set) var guidelines: String?
    public private(set) var guidelinesState: LoadState = .idle
    /// Members online now, with a few faces.
    public private(set) var online: CommunityActivity?
    /// Your profile in this community: level, reputation, check-in streak.
    public private(set) var me: UserProfile?

    public let latest: PostFeed
    public let following: PostFeed
    public let publicChats: PublicChatList
    public let leaderboard: Leaderboard
    public let activity: ActivityBoard
    public let wiki: WikiCatalogModel

    @ObservationIgnored private let session: AminoSession

    public init(session: AminoSession, community: Community) {
        self.session = session
        self.ndcId = community.ndcId
        self.community = community
        latest = PostFeed(session: session, ndcId: community.ndcId)
        following = PostFeed(session: session, ndcId: community.ndcId, source: .following)
        publicChats = PublicChatList(session: session, ndcId: community.ndcId)
        leaderboard = Leaderboard(session: session, ndcId: community.ndcId)
        activity = ActivityBoard(session: session, ndcId: community.ndcId)
        wiki = WikiCatalogModel(session: session, ndcId: community.ndcId)
    }

    public var layout: CommunityLayout { community.layout ?? .standard }
    public var pinned: [Post] { featured.filter(\.isPinned).map(\.post) }
    public var featuredPosts: [Post] { featured.filter { !$0.isPinned }.map(\.post) }

    /// The community's full info, the Featured page and who's online, together.
    public func load() async {
        guard !state.isLoading else { return }
        state = .loading
        async let info = session.client.community(ndcId)
        async let featuredLoad: Void = loadFeatured()
        async let onlineLoad: Void = refreshOnline()
        async let meLoad: Void = loadMe()
        do {
            community = try await info
            leaderboard.offer(layout.leaderboards)
            state = .loaded
        } catch {
            state = .failed(.wrap(error))
        }
        _ = await (featuredLoad, onlineLoad, meLoad)
    }

    public func loadFeatured() async {
        guard !featuredState.isLoading else { return }
        featuredState = .loading
        do {
            featured = try await session.client.featuredPosts(ndcId: ndcId, size: 50)
            featuredState = .loaded
        } catch {
            featuredState = .failed(.wrap(error))
        }
    }

    public func loadGuidelines(force: Bool = false) async {
        guard force || guidelinesState == .idle || guidelinesState.error != nil, !guidelinesState.isLoading else { return }
        guidelinesState = .loading
        do {
            guidelines = try await session.client.guidelines(ndcId: ndcId)
            guidelinesState = .loaded
        } catch {
            guidelinesState = .failed(.wrap(error))
        }
    }

    public func refreshOnline() async {
        online = try? await session.client.activity(.online, ndcId: ndcId, size: 10)
    }

    public func loadMe() async {
        guard let uid = session.uid else { return }
        me = try? await session.client.profile(uid: uid, ndcId: ndcId)
    }

    /// Keeps the Featured page in step with changes made on a post's own screen.
    public func update(_ post: Post) {
        if let index = featured.firstIndex(where: { $0.post.id == post.id }) { featured[index].post = post }
        latest.update(post)
        following.update(post)
    }
}

/// A community's public chats, recommended or newest first, paged.
@MainActor
@Observable
public final class PublicChatList {
    public let ndcId: Int
    public private(set) var order: AminoClient.PublicChatOrder = .recommended
    public private(set) var threads: [ChatThread] = []
    public private(set) var state: LoadState = .idle
    public private(set) var hasMore = true
    @ObservationIgnored private let session: AminoSession
    private static let pageSize = 30

    init(session: AminoSession, ndcId: Int) {
        self.session = session
        self.ndcId = ndcId
    }

    public func load(_ order: AminoClient.PublicChatOrder? = nil) async {
        if let order, order != self.order {
            self.order = order
            threads = []
        }
        state = .loading
        do {
            let page = try await session.client.publicChats(ndcId: ndcId, order: self.order, size: Self.pageSize)
            session.lives.note(page)
            threads = page
            hasMore = page.count == Self.pageSize
            state = .loaded
        } catch {
            state = .failed(.wrap(error))
        }
    }

    public func loadMore() async {
        guard hasMore, state == .loaded else { return }
        state = .loading
        do {
            let page = try await session.client.publicChats(ndcId: ndcId, order: order, start: threads.count, size: Self.pageSize)
            session.lives.note(page)
            let known = Set(threads.map(\.id))
            threads += page.filter { !known.contains($0.id) }
            hasMore = page.count == Self.pageSize
        } catch {}
        state = .loaded
    }
}

/// The community leaderboards, one board at a time.
@MainActor
@Observable
public final class Leaderboard {
    public let ndcId: Int
    public private(set) var kinds: [LeaderboardKind] = LeaderboardKind.allCases
    public private(set) var kind: LeaderboardKind = .activeToday
    public private(set) var rows: [RankedMember] = []
    public private(set) var state: LoadState = .idle
    @ObservationIgnored private var cache: [LeaderboardKind: [RankedMember]] = [:]
    @ObservationIgnored private let session: AminoSession

    init(session: AminoSession, ndcId: Int) {
        self.session = session
        self.ndcId = ndcId
    }

    /// The boards the community has turned on.
    func offer(_ kinds: [LeaderboardKind]) {
        guard !kinds.isEmpty else { return }
        self.kinds = kinds
        if !kinds.contains(kind) { kind = kinds[0] }
    }

    /// Shows a board, from memory first while it refreshes.
    public func show(_ kind: LeaderboardKind? = nil) async {
        if let kind { self.kind = kind }
        let shown = self.kind
        rows = cache[shown] ?? []
        state = .loading
        do {
            let fresh = try await session.client.leaderboard(shown, ndcId: ndcId, size: 50)
            cache[shown] = fresh
            guard shown == self.kind else { return }
            rows = fresh
            state = .loaded
        } catch {
            guard shown == self.kind else { return }
            state = .failed(.wrap(error))
        }
    }
}

/// "What's happening now!": who's online, what members are doing, and the staff and member lists.
@MainActor
@Observable
public final class ActivityBoard {
    public let ndcId: Int
    public private(set) var online: CommunityActivity?
    /// Chatting, reading posts, browsing… only the ones with someone in them.
    public private(set) var activities: [CommunityActivity] = []
    public private(set) var leaders: MemberPage?
    public private(set) var curators: MemberPage?
    public private(set) var state: LoadState = .idle
    @ObservationIgnored private let session: AminoSession

    init(session: AminoSession, ndcId: Int) {
        self.session = session
        self.ndcId = ndcId
    }

    public func load() async {
        state = .loading
        async let online = session.client.activity(.online, ndcId: ndcId, size: 30)
        async let topics = session.client.activity(ndcId: ndcId)
        async let leaders = session.client.members(.leaders, ndcId: ndcId, size: 50)
        async let curators = session.client.members(.curators, ndcId: ndcId, size: 50)
        do {
            let list = try await topics
            activities = list.filter { $0.kind != .online && $0.count > 0 }
            self.online = try? await online
            self.leaders = try? await leaders
            self.curators = try? await curators
            state = .loaded
        } catch {
            state = .failed(.wrap(error))
        }
    }

    /// People you followed from here, so their buttons stay "Following".
    public private(set) var followed: Set<String> = []

    public func follow(_ uid: String) async {
        followed.insert(uid)
        do { _ = try await session.client.follow(uid: uid, ndcId: ndcId) } catch { followed.remove(uid) }
    }

    /// Everyone doing one thing.
    public func everyone(_ kind: CommunityActivity.Kind) async throws -> [UserProfile] {
        try await session.client.activity(kind, ndcId: ndcId, size: 100).people
    }
}
