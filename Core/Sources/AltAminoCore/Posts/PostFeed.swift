import AminoKit
import Foundation
import Observation

/// A community's newest posts, or the newest from people you follow, paged.
@MainActor
@Observable
public final class PostFeed {
    public enum Source: Sendable { case latest, following }

    public let ndcId: Int
    public let source: Source
    public private(set) var posts: [Post] = []
    public private(set) var state: LoadState = .idle
    public private(set) var hasMore = true
    @ObservationIgnored private var nextToken: String?
    @ObservationIgnored private let session: AminoSession

    public init(session: AminoSession, ndcId: Int, source: Source = .latest) {
        self.session = session
        self.ndcId = ndcId
        self.source = source
    }

    private func page(after token: String? = nil) async throws -> PostPage {
        switch source {
        case .latest: try await session.client.latestPosts(ndcId: ndcId, pageToken: token)
        case .following: try await session.client.followingPosts(ndcId: ndcId, pageToken: token)
        }
    }

    public func load() async {
        guard !state.isLoading else { return }
        state = .loading
        do {
            let page = try await page()
            posts = page.posts
            nextToken = page.nextPageToken
            hasMore = page.nextPageToken != nil && !page.posts.isEmpty
            state = .loaded
        } catch {
            state = .failed(.wrap(error))
        }
    }

    public func loadMore() async {
        guard hasMore, state == .loaded, let token = nextToken else { return }
        state = .loading
        do {
            let page = try await page(after: token)
            let known = Set(posts.map(\.id))
            posts += page.posts.filter { !known.contains($0.id) }
            nextToken = page.nextPageToken
            hasMore = page.nextPageToken != nil && !page.posts.isEmpty
            state = .loaded
        } catch {
            state = .loaded
        }
    }

    /// Publishes a post, then reloads the feed so it shows at the top.
    public func publish(title: String, content: String, images: [PostImage]) async throws {
        try await session.client.createPost(ndcId: ndcId, title: title, content: content, images: images)
        await load()
    }

    /// Keeps the feed in step with changes made on the post's own screen.
    public func update(_ post: Post) {
        if let index = posts.firstIndex(where: { $0.id == post.id }) { posts[index] = post }
    }
}

/// One post with its comments; likes and comments apply at once.
@MainActor
@Observable
public final class PostModel {
    public private(set) var post: Post
    public private(set) var comments: [Comment] = []
    public private(set) var commentsState: LoadState = .idle
    public private(set) var canLoadMoreComments = true
    public var actionError: AminoError?
    /// Who gave the post props, most coins first.
    public private(set) var tippers: [Tipper] = []
    public private(set) var tippersState: LoadState = .idle
    @ObservationIgnored private let session: AminoSession
    private static let pageSize = 25

    /// Your own post: you can't give it props.
    public var isMine: Bool { post.author?.uid != nil && post.author?.uid == session.uid }
    /// Set once the post is deleted, so its screen can close.
    public private(set) var isDeleted = false
    public private(set) var isSavingFavorite = false

    /// Wiki only: whether you can add it to or take it off your Wikis. Your own entries are always
    /// there; others' only once they're approved for the catalog.
    public var canToggleFavorite: Bool { post.isWiki && !isMine && (post.isCurated || post.inMyFavorites == true) }

    public init(session: AminoSession, post: Post) {
        self.session = session
        self.post = post
    }

    /// The newest copy (for the lists that showed the old one).
    public func load() async {
        async let fresh = try? session.client.post(ndcId: post.ndcId, id: post.postId, kind: post.kind)
        await loadComments()
        if let fresh = await fresh { post = fresh }
    }

    public func loadComments(more: Bool = false) async {
        guard !commentsState.isLoading, !more || canLoadMoreComments else { return }
        commentsState = .loading
        do {
            let page = try await session.client.postComments(ndcId: post.ndcId, id: post.postId, kind: post.kind, start: more ? comments.count : 0, size: Self.pageSize)
            if more {
                let known = Set(comments.map(\.id))
                comments += page.filter { !known.contains($0.id) }
            } else {
                comments = page
            }
            canLoadMoreComments = page.count == Self.pageSize
            commentsState = .loaded
        } catch {
            commentsState = .failed(.wrap(error))
        }
    }

    public func toggleLike() async {
        let before = post
        post.isLiked.toggle()
        post.likes += post.isLiked ? 1 : -1
        do {
            try await session.client.setPostLiked(post.isLiked, ndcId: post.ndcId, id: post.postId, kind: post.kind)
        } catch {
            post = before
            actionError = .wrap(error)
        }
    }

    /// Gives the post props. Throws so the sheet can say why (not enough coins, too many tips).
    public func tip(_ coins: Int) async throws {
        let tip = try await session.client.tip(coins, post: post, transactionId: UUID().uuidString)
        post.tip = tip
        async let wallet: Void = session.refreshWallet()
        async let list: Void = loadTippers()
        _ = await (wallet, list)
    }

    public func loadTippers() async {
        guard !tippersState.isLoading else { return }
        tippersState = .loading
        do {
            tippers = try await session.client.tippers(of: post)
            tippersState = .loaded
        } catch {
            tippersState = .failed(.wrap(error))
        }
    }

    /// Wiki only: adds it to your Wikis, or takes it off.
    public func toggleFavorite() async {
        guard canToggleFavorite, let uid = session.uid, !isSavingFavorite else { return }
        isSavingFavorite = true
        defer { isSavingFavorite = false }
        let saving = post.inMyFavorites != true
        do {
            if saving {
                try await session.client.saveWiki(ndcId: post.ndcId, itemId: post.postId, uid: uid)
            } else {
                try await session.client.unsaveWiki(ndcId: post.ndcId, itemId: post.postId, uid: uid)
            }
            post.inMyFavorites = saving
        } catch {
            actionError = .wrap(error)
        }
    }

    /// Wiki only: asks the curators to add your entry to the catalog.
    public func submitToCatalog(note: String) async -> Bool {
        do {
            try await session.client.submitWikiToCatalog(ndcId: post.ndcId, itemId: post.postId, message: note)
            return true
        } catch {
            actionError = .wrap(error)
            return false
        }
    }

    /// Saves your edits. Throws so the editor can say why and stay open.
    public func edit(title: String, content: String, keeping: [MediaItem], images: [PostImage], wiki: WikiStyle?) async throws {
        let favorite = post.inMyFavorites
        var saved = try await session.client.editPost(post, title: title, content: content, keeping: keeping, images: images, wiki: wiki)
        saved.inMyFavorites = favorite
        post = saved
    }

    public func delete() async {
        do {
            try await session.client.deletePost(post)
            isDeleted = true
        } catch {
            actionError = .wrap(error)
        }
    }

    @discardableResult
    public func comment(_ text: String) async -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        do {
            let comment = try await session.client.commentOnPost(text, ndcId: post.ndcId, id: post.postId, kind: post.kind)
            comments.insert(comment, at: 0)
            post.commentsCount += 1
            return true
        } catch {
            actionError = .wrap(error)
            return false
        }
    }
}
