import Foundation

// The calls the apps use today. Each one is a thin wrapper around an Endpoint, so adding more is cheap.

extension AminoClient {
    // MARK: Users

    /// A user's profile, globally (ndcId 0) or in one community.
    public func profile(uid: String, ndcId: Int = 0) async throws -> UserProfile {
        try await perform(.field(APIPath.scope(ndcId) + "/user-profile/\(uid)", key: "userProfile"))
    }

    /// Follows a user and returns their updated profile.
    @discardableResult
    public func follow(uid: String, ndcId: Int = 0) async throws -> UserProfile {
        try await perform(.field(APIPath.scope(ndcId) + "/user-profile/\(uid)/member", method: .post, body: [:], key: "userProfile"))
    }

    public func unfollow(uid: String, ndcId: Int = 0) async throws {
        guard let me = credentials?.uid else { throw AminoError(.notSignedIn, message: "Not signed in") }
        try await perform(.action(.delete, APIPath.scope(ndcId) + "/user-profile/\(uid)/member/\(me)"))
    }

    /// Comments on a user's wall, newest first.
    public func wall(uid: String, ndcId: Int = 0, start: Int = 0, size: Int = 25) async throws -> [Comment] {
        try await perform(.list(APIPath.scope(ndcId) + "/user-profile/\(uid)/\(ndcId == 0 ? "g-comment" : "comment")",
                                query: [("sort", "newest"), ("start", "\(start)"), ("size", "\(size)")], key: "commentList"))
    }

    public func postOnWall(_ text: String, uid: String, ndcId: Int = 0) async throws -> Comment {
        try await perform(.field(APIPath.scope(ndcId) + "/user-profile/\(uid)/\(ndcId == 0 ? "g-comment" : "comment")",
                                 method: .post, body: ["content": .string(text), "mediaList": [], "eventSource": "UserProfileView"], key: "comment"))
    }

    /// Likes or unlikes a wall comment.
    public func setLiked(_ liked: Bool, comment commentId: String, wallOf uid: String, ndcId: Int = 0) async throws {
        let path = ndcId == 0 ? "/g/s/user-profile/\(uid)/g-comment/\(commentId)/g-vote" : "/x\(ndcId)/s/user-profile/\(uid)/comment/\(commentId)/vote"
        if liked {
            try await perform(.action(.post, path, body: ["value": 1, "eventSource": "UserProfileView"]))
        } else {
            try await perform(.action(.delete, path))
        }
    }

    // MARK: Communities

    /// Communities the signed-in user has joined.
    public func joinedCommunities(start: Int = 0, size: Int = 100) async throws -> [Community] {
        try await perform(.list("/g/s/community/joined", query: [("v", "1"), ("start", "\(start)"), ("size", "\(size)")], key: "communityList"))
    }

    public func community(_ ndcId: Int) async throws -> Community {
        try await perform(.field("/x\(ndcId)/s/community/info", query: [("withInfluencerList", "1"), ("withTopicList", "true")], key: "community"))
    }

    /// Communities to discover. Works signed out too.
    public func suggestedCommunities(start: Int = 0, size: Int = 50) async throws -> [Community] {
        try await perform(.list("/g/s/community/suggested", query: [("start", "\(start)"), ("size", "\(size)")], requiresSession: false, key: "communityList"))
    }

    /// Coins in the user's wallet.
    public func coins() async throws -> Int {
        try await perform(Endpoint<Int>(.get, "/g/s/wallet") { data in
            try ResponseReader.decode(data).object("wallet")?.int("totalCoins") ?? 0
        })
    }

    /// Checks in to a community for today. Returns false if already checked in today.
    @discardableResult
    public func checkIn(ndcId: Int) async throws -> Bool {
        do {
            try await perform(.action(.post, "/x\(ndcId)/s/check-in", body: ["timezone": .int(TimeZone.current.secondsFromGMT() / 60)]))
            return true
        } catch let error as AminoError where error.code == 2601 {
            return false
        }
    }

    // MARK: Chats

    /// Chats the user is in, most recently active first. ndcId 0 gives global chats.
    public func joinedChats(ndcId: Int, start: Int = 0, size: Int = 50) async throws -> [ChatThread] {
        try await perform(.list(APIPath.scope(ndcId) + "/chat/thread", query: [("type", "joined-me"), ("start", "\(start)"), ("size", "\(size)")], key: "threadList"))
    }

    /// Recommended public chats in a community.
    public func publicChats(ndcId: Int, start: Int = 0, size: Int = 25) async throws -> [ChatThread] {
        try await perform(.list("/x\(ndcId)/s/chat/thread", query: [("type", "public-all"), ("filterType", "recommended"), ("start", "\(start)"), ("size", "\(size)")], key: "threadList"))
    }

    public func chat(ndcId: Int, threadId: String) async throws -> ChatThread {
        try await perform(.field(APIPath.scope(ndcId) + "/chat/thread/\(threadId)", key: "thread"))
    }

    /// Opens the private chat with a user (the server reuses an existing one).
    public func startPrivateChat(with uid: String, ndcId: Int) async throws -> ChatThread {
        try await perform(.field(APIPath.scope(ndcId) + "/chat/thread", method: .post,
                                 body: ["type": 0, "inviteeUids": [.string(uid)], "initialMessageContent": .null], key: "thread"))
    }

    public func setDoNotDisturb(_ on: Bool, ndcId: Int, threadId: String) async throws {
        guard let me = credentials?.uid else { throw AminoError(.notSignedIn, message: "Not signed in") }
        try await perform(.action(.post, APIPath.scope(ndcId) + "/chat/thread/\(threadId)/member/\(me)/alert", body: ["alertOption": .int(on ? 2 : 1)]))
    }

    public func setPinned(_ pinned: Bool, ndcId: Int, threadId: String) async throws {
        try await perform(.action(.post, APIPath.scope(ndcId) + "/chat/thread/\(threadId)/\(pinned ? "pin" : "unpin")", body: [:]))
    }

    public func leaveChat(ndcId: Int, threadId: String) async throws {
        guard let me = credentials?.uid else { throw AminoError(.notSignedIn, message: "Not signed in") }
        try await perform(.action(.delete, APIPath.scope(ndcId) + "/chat/thread/\(threadId)/member/\(me)"))
    }

    public func chatMembers(ndcId: Int, threadId: String, start: Int = 0, size: Int = 100) async throws -> [UserProfile] {
        try await perform(.list(APIPath.scope(ndcId) + "/chat/thread/\(threadId)/member", query: [("start", "\(start)"), ("size", "\(size)"), ("type", "default"), ("cv", "1.2")], key: "memberList"))
    }

    /// One page of history, newest first. Pass the previous page's token to go further back.
    public func messages(ndcId: Int, threadId: String, before pageToken: String? = nil, size: Int = 50) async throws -> MessagePage {
        var query = [("v", "2"), ("pagingType", "t"), ("size", "\(size)")]
        if let pageToken { query.append(("pageToken", pageToken)) }
        return try await perform(.whole(APIPath.scope(ndcId) + "/chat/thread/\(threadId)/message", query: query))
    }

    /// The longest text message the server accepts (Config.MAX_TEXT_SIZE).
    public static let maxMessageLength = 2000

    /// Sends a text message and returns the server's copy. `clientRefId` comes back on the message
    /// (and on the websocket copy), which is how a pending message is matched to the real one.
    public func sendText(
        _ text: String, ndcId: Int, threadId: String, clientRefId: Int, replyTo replyMessageId: String? = nil
    ) async throws -> ChatMessage {
        guard text.count <= Self.maxMessageLength else {
            throw AminoError(.api(code: APICode.messageTooLong), message: "Messages can be at most \(Self.maxMessageLength) characters.")
        }
        var body: [String: JSONValue] = [
            "type": 0,
            "content": .string(text),
            "clientRefId": .int(clientRefId),
            "attachedObject": nil,
        ]
        if let replyMessageId { body["replyMessageId"] = .string(replyMessageId) }
        return try await perform(.field(APIPath.scope(ndcId) + "/chat/thread/\(threadId)/message", method: .post, body: body, key: "message"))
    }

    /// Marks a chat read up to `message`.
    public func markRead(ndcId: Int, threadId: String, upTo message: ChatMessage) async throws {
        let body: [String: JSONValue] = [
            "messageId": .string(message.messageId),
            "createdTime": .string(AminoDate.format(message.createdTime)),
        ]
        try await perform(.action(.post, APIPath.scope(ndcId) + "/chat/thread/\(threadId)/mark-as-read", body: body))
    }

    /// A fresh clientRefId for a message about to be sent.
    public nonisolated static func makeClientRefId() -> Int {
        Int.random(in: 100_000_000...999_999_999)
    }
}
