import AminoKit
import Foundation
import Observation

/// One user's profile and wall, with follow, wall posts and likes applied optimistically.
@MainActor
@Observable
public final class ProfileModel {
    public let uid: String
    public let ndcId: Int
    public private(set) var profile: UserProfile?
    public private(set) var state: LoadState = .idle
    public private(set) var wall: [Comment] = []
    public private(set) var wallState: LoadState = .idle
    public private(set) var canLoadMoreWall = true
    public private(set) var isChangingFollow = false
    /// The last action that failed, for a brief message.
    public var actionError: AminoError?

    @ObservationIgnored private let session: AminoSession
    private static let pageSize = 25

    public init(session: AminoSession, uid: String, ndcId: Int, preview: UserProfile? = nil) {
        self.session = session
        self.uid = uid
        self.ndcId = ndcId
        profile = preview
    }

    public var isMe: Bool { uid == session.uid }

    public func load() async {
        guard !state.isLoading else { return }
        state = .loading
        async let fresh = session.client.profile(uid: uid, ndcId: ndcId)
        async let comments = session.client.wall(uid: uid, ndcId: ndcId, size: Self.pageSize)
        do {
            profile = try await fresh
            state = .loaded
        } catch {
            state = .failed(.wrap(error))
        }
        do {
            let page = try await comments
            wall = page
            canLoadMoreWall = page.count == Self.pageSize
            wallState = .loaded
        } catch {
            wallState = .failed(.wrap(error))
        }
    }

    public func loadMoreWall() async {
        guard canLoadMoreWall, !wallState.isLoading, !wall.isEmpty else { return }
        wallState = .loading
        do {
            let page = try await session.client.wall(uid: uid, ndcId: ndcId, start: wall.count, size: Self.pageSize)
            let known = Set(wall.map(\.id))
            wall += page.filter { !known.contains($0.id) }
            canLoadMoreWall = page.count == Self.pageSize
            wallState = .loaded
        } catch {
            wallState = .failed(.wrap(error))
        }
    }

    public func toggleFollow() async {
        guard var current = profile, !isMe, !isChangingFollow else { return }
        isChangingFollow = true
        defer { isChangingFollow = false }
        let follow = !current.isFollowing
        let before = current
        current.followingStatus ^= 1
        current.followersCount += follow ? 1 : -1
        profile = current
        do {
            if follow {
                let updated = try await session.client.follow(uid: uid, ndcId: ndcId)
                profile = updated.isFollowing ? updated : current
            } else {
                try await session.client.unfollow(uid: uid, ndcId: ndcId)
            }
        } catch {
            profile = before
            actionError = .wrap(error)
        }
    }

    /// Posts on the wall. Returns false (and keeps nothing) if it failed.
    @discardableResult
    public func post(_ text: String) async -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        do {
            let comment = try await session.client.postOnWall(text, uid: uid, ndcId: ndcId)
            wall.insert(comment, at: 0)
            profile?.wallCount += 1
            return true
        } catch {
            actionError = .wrap(error)
            return false
        }
    }

    public func toggleLike(_ comment: Comment) async {
        guard let index = wall.firstIndex(where: { $0.id == comment.id }) else { return }
        let like = !comment.isLiked
        wall[index].myVote = like ? 1 : 0
        wall[index].votes += like ? 1 : -1
        do {
            try await session.client.setLiked(like, comment: comment.id, wallOf: uid, ndcId: ndcId)
        } catch {
            if let i = wall.firstIndex(where: { $0.id == comment.id }) { wall[i] = comment }
            actionError = .wrap(error)
        }
    }

    /// Saves your nickname, bio and (optionally) a new avatar.
    @discardableResult
    public func saveEdits(nickname: String, bio: String, avatarJPEG: Data?) async -> Bool {
        guard isMe else { return false }
        do {
            var icon: URL?
            if let avatarJPEG { icon = try await session.client.uploadImage(avatarJPEG) }
            let updated = try await session.client.updateProfile(ndcId: ndcId, nickname: nickname, bio: bio, icon: icon)
            profile = updated
            session.didUpdate(updated)
            return true
        } catch {
            actionError = .wrap(error)
            return false
        }
    }

    /// The private chat with this user, created if needed.
    public func privateChat() async -> ChatThread? {
        // Open the chat you already have with them. Asking the server to create one that exists
        // fails with an internal server error (and would add a "started a chat" line anyway).
        if let existing = await existingPrivateChat() {
            DebugLog.log("profile", "chat with \(uid.prefix(8)): existing \(existing.threadId.prefix(8))")
            return existing
        }
        do {
            let thread = try await session.client.startPrivateChat(with: uid, ndcId: ndcId)
            DebugLog.log("profile", "chat with \(uid.prefix(8)): started \(thread.threadId.prefix(8))")
            return thread
        } catch {
            DebugLog.log("profile", "chat with \(uid.prefix(8)) failed: \(error)")
            actionError = .wrap(error)
            return nil
        }
    }

    /// Your 1-to-1 chat with this user in this community, if you have one.
    private func existingPrivateChat() async -> ChatThread? {
        let size = 100
        for page in 0..<5 {
            guard let chats = try? await session.client.joinedChats(ndcId: ndcId, start: page * size, size: size) else { return nil }
            if let match = chats.first(where: { $0.kind == .privateChat && $0.membersSummary.contains { $0.uid == uid } }) {
                return match
            }
            if chats.count < size { return nil }
        }
        return nil
    }
}
