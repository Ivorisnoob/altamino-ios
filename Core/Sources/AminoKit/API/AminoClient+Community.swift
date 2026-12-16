import Foundation

/// A community's front page: featured posts, feeds, guidelines, leaderboards, who's around.
extension AminoClient {
    public enum MemberList: String, Sendable {
        case leaders, curators, recent
    }

    public enum PublicChatOrder: String, Sendable {
        case recommended, latest
    }

    public func featuredPosts(ndcId: Int, start: Int = 0, size: Int = 25) async throws -> [FeaturedPost] {
        try await perform(.list("/x\(ndcId)/s/feed/featured", query: [("start", "\(start)"), ("size", "\(size)")], key: "featuredList"))
    }

    /// Posts from people you follow in a community.
    public func followingPosts(ndcId: Int, pageToken: String? = nil, size: Int = 25) async throws -> PostPage {
        var query = [("pagingType", "t"), ("size", "\(size)")]
        if let pageToken { query.append(("pageToken", pageToken)) }
        return try await perform(.whole("/x\(ndcId)/s/feed/blog-following", query: query))
    }

    /// The community's guidelines, in Amino's post formatting.
    public func guidelines(ndcId: Int) async throws -> String {
        let guideline: CommunityGuideline = try await perform(.field("/x\(ndcId)/s/community/guideline", key: "communityGuideline"))
        return guideline.content
    }

    public func leaderboard(_ kind: LeaderboardKind, ndcId: Int, start: Int = 0, size: Int = 50) async throws -> [RankedMember] {
        try await perform(.list("/g/s-x\(ndcId)/community/leaderboard",
                                query: [("rankingType", "\(kind.rawValue)"), ("start", "\(start)"), ("size", "\(size)")], key: "userProfileList"))
    }

    /// What members are doing right now, a few faces each.
    public func activity(ndcId: Int) async throws -> [CommunityActivity] {
        try await perform(.list("/x\(ndcId)/s/live-layer/homepage", query: [("v", "2")], key: "liveLayerList"))
    }

    /// Everyone doing one thing right now.
    public func activity(_ kind: CommunityActivity.Kind, ndcId: Int, start: Int = 0, size: Int = 50) async throws -> CommunityActivity {
        try await perform(.whole("/x\(ndcId)/s/live-layer",
                                 query: [("topic", kind.topic(ndcId: ndcId)), ("start", "\(start)"), ("size", "\(size)")]))
    }

    /// Discover's "Live now": live chats across communities. The feed's address comes from the
    /// Discover page's layout, so it follows whatever module the server sets up.
    public func liveNow(size: Int = 20) async throws -> [LiveNowChat] {
        let modules: [DiscoverModule] = try await perform(.list("/g/s/home/discover/content-modules", key: "contentModuleList"))
        guard let module = modules.first(where: { $0.type == "RecommendedChats" }), !module.dataURL.isEmpty else { return [] }
        let parts = module.dataURL.split(separator: "?", maxSplits: 1).map(String.init)
        var query: [(String, String)] = (parts.count > 1 ? parts[1] : "").split(separator: "&").compactMap { pair in
            let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
            return kv.count == 2 ? (kv[0], kv[1].removingPercentEncoding ?? kv[1]) : nil
        }
        query += [("start", "0"), ("size", "\(size)")]
        let page: LiveNowPage = try await perform(.whole("/g/s" + parts[0], query: query))
        return page.chats
    }

    public func members(_ list: MemberList, ndcId: Int, start: Int = 0, size: Int = 25) async throws -> MemberPage {
        try await perform(.whole("/x\(ndcId)/s/user-profile", query: [("type", list.rawValue), ("start", "\(start)"), ("size", "\(size)")]))
    }
}
