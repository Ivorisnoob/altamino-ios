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

    /// People a user follows.
    public func following(uid: String, ndcId: Int = 0, start: Int = 0, size: Int = 100) async throws -> [UserProfile] {
        try await perform(.list(APIPath.scope(ndcId) + "/user-profile/\(uid)/joined", query: [("start", "\(start)"), ("size", "\(size)")], key: "userProfileList"))
    }

    /// People who follow a user.
    public func followers(uid: String, ndcId: Int = 0, start: Int = 0, size: Int = 100) async throws -> [UserProfile] {
        try await perform(.list(APIPath.scope(ndcId) + "/user-profile/\(uid)/member", query: [("start", "\(start)"), ("size", "\(size)")], key: "userProfileList"))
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

    /// Uploads a JPEG and returns its link, for avatars and backgrounds.
    public func uploadImage(_ jpeg: Data) async throws -> URL {
        try await perform(.upload(jpeg, contentType: "image/jpeg"))
    }

    /// Changes your nickname, bio and/or avatar (in one community, or globally for ndcId 0).
    public func updateProfile(ndcId: Int = 0, nickname: String? = nil, bio: String? = nil, icon: URL? = nil) async throws -> UserProfile {
        guard let me = credentials?.uid else { throw AminoError(.notSignedIn, message: "Not signed in") }
        var body: [String: JSONValue] = [:]
        if let nickname { body["nickname"] = .string(nickname) }
        if let bio { body["content"] = .string(bio) }
        if let icon { body["icon"] = .string(icon.absoluteString) }
        return try await perform(.field(APIPath.scope(ndcId) + "/user-profile/\(me)", method: .post, body: body, key: "userProfile"))
    }

    // MARK: Communities

    /// Communities the signed-in user has joined.
    public func joinedCommunities(start: Int = 0, size: Int = 100) async throws -> [Community] {
        try await perform(joinedCommunitiesEndpoint(start: start, size: size))
    }

    /// The communities list as last loaded, for showing something before the network answers.
    public func cachedJoinedCommunities() -> [Community]? {
        cachedValue(joinedCommunitiesEndpoint(start: 0, size: 100))
    }

    private func joinedCommunitiesEndpoint(start: Int, size: Int) -> Endpoint<[Community]> {
        Endpoint<[Community]>.list("/g/s/community/joined", query: [("v", "1"), ("start", "\(start)"), ("size", "\(size)")], key: "communityList")
            .cached(as: start == 0 ? "communities" : nil)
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

    /// Communities matching a search.
    public func searchCommunities(_ query: String, start: Int = 0, size: Int = 25) async throws -> [Community] {
        try await perform(.list("/g/s/community/search", query: [("q", query), ("language", "en"), ("start", "\(start)"), ("size", "\(size)")], key: "communityList"))
    }

    public func joinCommunity(_ ndcId: Int) async throws {
        try await perform(.action(.post, "/x\(ndcId)/s/community/join", body: [:]))
    }

    public func leaveCommunity(_ ndcId: Int) async throws {
        try await perform(.action(.post, "/x\(ndcId)/s/community/leave", body: [:]))
    }

    /// Notifications, globally (ndcId 0) or in one community.
    public func notifications(ndcId: Int = 0, start: Int = 0, size: Int = 25) async throws -> [AppNotification] {
        try await perform(.list(APIPath.scope(ndcId) + "/notification", query: [("start", "\(start)"), ("size", "\(size)")], key: "notificationList"))
    }

    public func markNotificationsChecked(ndcId: Int = 0) async throws {
        try await perform(.action(.post, APIPath.scope(ndcId) + "/notification/checked", body: [:]))
    }

    // MARK: Posts

    /// The newest posts in a community.
    public func latestPosts(ndcId: Int, pageToken: String? = nil, size: Int = 25) async throws -> PostPage {
        var query = [("pagingType", "t"), ("size", "\(size)")]
        if let pageToken { query.append(("pageToken", pageToken)) }
        return try await perform(.whole("/x\(ndcId)/s/feed/blog-all", query: query))
    }

    /// One post or wiki entry, fresh.
    public func post(ndcId: Int, id: String, kind: Post.Kind = .blog) async throws -> Post {
        try await perform(Endpoint<Post>(.get, "/x\(ndcId)/s/\(kind.path)/\(id)") { data in
            let answer = try ResponseReader.decode(data)
            guard var post = answer.value(kind.path, Post.self) else {
                throw AminoError(.decoding, message: "The server's answer had no \(kind.path).")
            }
            // Wikis only: whether it's on your Wikis tab.
            post.inMyFavorites = answer.bool("inMyFavorites")
            return post
        })
    }

    /// Publishes a post. Pictures are uploaded first; each is shown where the text has its
    /// [IMG=key], and ones the text doesn't place go after it.
    public func createPost(ndcId: Int, title: String, content: String, images: [PostImage]) async throws {
        let (body, media) = try await uploadPostMedia(content: content, images: images)
        try await perform(.action(.post, "/x\(ndcId)/s/blog", body: [
            "type": 0,
            "title": .string(title),
            "content": .string(body),
            "mediaList": .array(media),
            "extensions": ["fansOnly": false],
            "eventSource": "GlobalComposeMenu",
        ]))
    }

    /// Saves changes to your own post or wiki entry. `keeping` is the media already on it that
    /// stays; new pictures are uploaded and added. Wiki details and colour are wiki-only.
    public func editPost(_ post: Post, title: String, content: String, keeping: [MediaItem], images: [PostImage],
                         wiki: WikiStyle? = nil) async throws -> Post {
        let (text, added) = try await uploadPostMedia(content: content, images: images)
        var body: [String: JSONValue] = [
            post.isWiki ? "label" : "title": .string(title),
            "content": .string(text),
            "mediaList": .array(keeping.map(\.json) + added),
            "eventSource": "PostDetailView",
        ]
        if let wiki { body["extensions"] = wiki.extensions }
        return try await perform(.field("/x\(post.ndcId)/s/\(post.kind.path)/\(post.postId)", method: .post, body: body, key: post.kind.path))
    }

    /// Deletes your own post or wiki entry.
    public func deletePost(_ post: Post) async throws {
        try await perform(.action(.delete, "/x\(post.ndcId)/s/\(post.kind.path)/\(post.postId)"))
    }

    /// Uploads a post's new pictures and returns the text, with a tag added at the end for each
    /// picture the text doesn't place, and their mediaList entries.
    func uploadPostMedia(content: String, images: [PostImage]) async throws -> (String, [JSONValue]) {
        var media: [JSONValue] = []
        var body = content
        for image in images {
            let url = try await uploadImage(image.jpeg)
            media.append(MediaItem(url: url, key: image.key).json)
            if !body.localizedCaseInsensitiveContains(image.tag) { body += "\n\(image.tag)" }
        }
        return (body, media)
    }

    public func setPostLiked(_ liked: Bool, ndcId: Int, id: String, kind: Post.Kind = .blog) async throws {
        let path = "/x\(ndcId)/s/\(kind.path)/\(id)/vote"
        if liked {
            try await perform(.action(.post, path, body: ["value": 4, "eventSource": "PostDetailView"]))
        } else {
            try await perform(.action(.delete, path))
        }
    }

    public func postComments(ndcId: Int, id: String, kind: Post.Kind = .blog, start: Int = 0, size: Int = 25) async throws -> [Comment] {
        try await perform(.list("/x\(ndcId)/s/\(kind.path)/\(id)/comment", query: [("sort", "newest"), ("start", "\(start)"), ("size", "\(size)")], key: "commentList"))
    }

    public func commentOnPost(_ text: String, ndcId: Int, id: String, kind: Post.Kind = .blog) async throws -> Comment {
        try await perform(.field("/x\(ndcId)/s/\(kind.path)/\(id)/comment", method: .post,
                                 body: ["content": .string(text), "mediaList": [], "eventSource": "PostDetailView"], key: "comment"))
    }

    // MARK: Chats

    /// Chats the user is in, most recently active first. ndcId 0 gives global chats.
    public func joinedChats(ndcId: Int, start: Int = 0, size: Int = 50) async throws -> [ChatThread] {
        try await perform(joinedChatsEndpoint(ndcId: ndcId, start: start, size: size))
    }

    public func cachedJoinedChats(ndcId: Int, size: Int = 50) -> [ChatThread]? {
        cachedValue(joinedChatsEndpoint(ndcId: ndcId, start: 0, size: size))
    }

    private func joinedChatsEndpoint(ndcId: Int, start: Int, size: Int) -> Endpoint<[ChatThread]> {
        Endpoint<[ChatThread]>.list(APIPath.scope(ndcId) + "/chat/thread", query: [("type", "joined-me"), ("start", "\(start)"), ("size", "\(size)")], key: "threadList")
            .cached(as: start == 0 ? "chats-\(ndcId)" : nil)
    }

    /// A community's public chats, recommended ones first or newest first.
    public func publicChats(ndcId: Int, order: PublicChatOrder = .recommended, start: Int = 0, size: Int = 25) async throws -> [ChatThread] {
        try await perform(.list("/x\(ndcId)/s/chat/thread", query: [("type", "public-all"), ("filterType", order.rawValue), ("start", "\(start)"), ("size", "\(size)")], key: "threadList"))
    }

    public func chat(ndcId: Int, threadId: String) async throws -> ChatThread {
        try await perform(.field(APIPath.scope(ndcId) + "/chat/thread/\(threadId)", key: "thread"))
    }

    /// Starts a group chat with these people.
    public func startGroupChat(with uids: [String], title: String, ndcId: Int) async throws -> ChatThread {
        try await perform(.field(APIPath.scope(ndcId) + "/chat/thread", method: .post,
                                 body: ["type": 1, "inviteeUids": .array(uids.map { .string($0) }), "title": .string(title),
                                        "initialMessageContent": .null], key: "thread"))
    }

    /// Opens the private chat with a user (the server reuses an existing one).
    /// Your existing 1-to-1 chat with someone, or nil. The official client asks this before
    /// creating a chat, and so should we: creating one that already exists fails on the server.
    public func existingPrivateChat(with uid: String, ndcId: Int) async throws -> ChatThread? {
        do {
            let found: [ChatThread] = try await perform(.list(APIPath.scope(ndcId) + "/chat/thread",
                                                              query: [("type", "exist-single"), ("q", uid)], key: "threadList"))
            return found.first
        } catch let error as AminoError where error.code == APICode.noSuchChat {
            return nil
        }
    }

    /// Opens a 1-to-1 chat: your existing one with them, or a new one when there's none.
    /// Every "message this person" path goes through here, so none of them can hit the server's
    /// internal error for creating a chat that already exists.
    public func startPrivateChat(with uid: String, ndcId: Int) async throws -> ChatThread {
        if let existing = try await existingPrivateChat(with: uid, ndcId: ndcId) { return existing }
        return try await perform(.field(APIPath.scope(ndcId) + "/chat/thread", method: .post,
                                 body: ["type": 0, "inviteeUids": [.string(uid)], "initialMessageContent": .null], key: "thread"))
    }

    /// Sets a chat's background (hosts and co-hosts only).
    public func setChatBackground(_ jpeg: Data, ndcId: Int, threadId: String) async throws {
        guard let me = credentials?.uid else { throw AminoError(.notSignedIn, message: "Not signed in") }
        try await perform(.action(.post, APIPath.scope(ndcId) + "/chat/thread/\(threadId)/member/\(me)/background",
                                  body: ["mediaUploadValue": .string(jpeg.base64EncodedString())]))
    }

    /// Joins a public chat.
    public func joinChat(ndcId: Int, threadId: String) async throws {
        guard let me = credentials?.uid else { throw AminoError(.notSignedIn, message: "Not signed in") }
        try await perform(.action(.post, APIPath.scope(ndcId) + "/chat/thread/\(threadId)/member/\(me)", body: [:]))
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

    /// Hosts and co-hosts: removes someone from a chat. Without `allowRejoin` they're banned from it.
    public func removeChatMember(_ uid: String, allowRejoin: Bool, ndcId: Int, threadId: String) async throws {
        try await perform(.action(.delete, APIPath.scope(ndcId) + "/chat/thread/\(threadId)/member/\(uid)?allowRejoin=\(allowRejoin ? 1 : 0)"))
    }

    /// Organizers: sets who may go on stage in the chat's voice chats.
    public func setStageAccess(_ access: StageAccess, ndcId: Int, threadId: String) async throws {
        try await perform(.action(.post, APIPath.scope(ndcId) + "/chat/thread/\(threadId)/vvchat-permission",
                                  body: ["vvChatJoinType": .int(access.rawValue)]))
    }

    /// Rings a chat member into the chat's running voice chat.
    public func inviteToLive(_ uid: String, ndcId: Int, threadId: String) async throws {
        try await perform(.action(.post, APIPath.scope(ndcId) + "/chat/thread/\(threadId)/member/\(uid)/invite-av-chat", body: [:]))
    }

    public func chatMembers(ndcId: Int, threadId: String, start: Int = 0, size: Int = 100) async throws -> [UserProfile] {
        try await perform(.list(APIPath.scope(ndcId) + "/chat/thread/\(threadId)/member", query: [("start", "\(start)"), ("size", "\(size)"), ("type", "default"), ("cv", "1.2")], key: "memberList"))
    }

    /// One page of history, newest first. Pass the previous page's token to go further back.
    public func messages(ndcId: Int, threadId: String, before pageToken: String? = nil, size: Int = 50) async throws -> MessagePage {
        try await perform(messagesEndpoint(ndcId: ndcId, threadId: threadId, before: pageToken, size: size))
    }

    /// The newest page of a chat as last loaded.
    public func cachedMessages(ndcId: Int, threadId: String, size: Int = 50) -> MessagePage? {
        cachedValue(messagesEndpoint(ndcId: ndcId, threadId: threadId, before: nil, size: size))
    }

    private func messagesEndpoint(ndcId: Int, threadId: String, before pageToken: String?, size: Int) -> Endpoint<MessagePage> {
        var query = [("v", "2"), ("pagingType", "t"), ("size", "\(size)")]
        if let pageToken { query.append(("pageToken", pageToken)) }
        return Endpoint<MessagePage>.whole(APIPath.scope(ndcId) + "/chat/thread/\(threadId)/message", query: query)
            .cached(as: pageToken == nil ? "messages-\(ndcId)-\(threadId)" : nil)
    }

    /// The longest text message the server accepts (Config.MAX_TEXT_SIZE).
    public static let maxMessageLength = 2000

    /// Sends a text message and returns the server's copy. `clientRefId` comes back on the message
    /// (and on the websocket copy), which is how a pending message is matched to the real one.
    public func sendText(
        _ text: String, ndcId: Int, threadId: String, clientRefId: Int, replyTo replyMessageId: String? = nil, mentions: [String] = []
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
        if !mentions.isEmpty {
            body["extensions"] = ["mentionedArray": .array(mentions.map { ["uid": .string($0)] })]
        }
        return try await perform(.field(APIPath.scope(ndcId) + "/chat/thread/\(threadId)/message", method: .post, body: body, key: "message"))
    }

    /// Changes the text of one of your own text messages.
    public func editMessage(ndcId: Int, threadId: String, messageId: String, content: String) async throws {
        guard content.count <= Self.maxMessageLength else {
            throw AminoError(.api(code: APICode.messageTooLong), message: "Messages can be at most \(Self.maxMessageLength) characters.")
        }
        try await perform(.action(.post, APIPath.scope(ndcId) + "/chat/thread/\(threadId)/message/\(messageId)",
                                  body: ["content": .string(content)]))
    }

    /// Sends text, a photo, a sticker or a voice note and returns the server's copy.
    public func send(
        _ content: OutgoingContent, ndcId: Int, threadId: String, clientRefId: Int, replyTo replyMessageId: String? = nil
    ) async throws -> ChatMessage {
        if case .text(let text, let mentions) = content {
            return try await sendText(text, ndcId: ndcId, threadId: threadId, clientRefId: clientRefId, replyTo: replyMessageId, mentions: mentions)
        }
        var body: [String: JSONValue] = ["clientRefId": .int(clientRefId), "attachedObject": nil]
        switch content {
        case .text:
            break
        case .image(let data):
            body["type"] = 0
            body["mediaType"] = 100
            body["mediaUploadValue"] = .string(data.base64EncodedString())
            body["mediaUploadValueContentType"] = "image/jpg"
            body["mediaUhqEnabled"] = true
        case .sticker(let sticker):
            body["type"] = 3
            body["stickerId"] = .string(sticker.stickerId)
        case .voice(let data, _):
            body["type"] = 2
            body["mediaType"] = 110
            body["mediaUploadValue"] = .string(data.base64EncodedString())
            body["mediaUploadValueContentType"] = "audio/aac"
        }
        if let replyMessageId { body["replyMessageId"] = .string(replyMessageId) }
        return try await perform(.field(APIPath.scope(ndcId) + "/chat/thread/\(threadId)/message", method: .post, body: body, key: "message"))
    }

    /// Deletes one of your own messages.
    public func deleteMessage(ndcId: Int, threadId: String, messageId: String) async throws {
        try await perform(.action(.delete, APIPath.scope(ndcId) + "/chat/thread/\(threadId)/message/\(messageId)"))
    }

    /// Adds an emoji reaction (or removes it with `add: false`) and returns the message's reactions after the change.
    public func react(_ emoji: String, add: Bool, ndcId: Int, threadId: String, messageId: String) async throws -> [ChatMessage.Reaction] {
        let path = APIPath.scope(ndcId) + "/chat/thread/\(threadId)/message/\(messageId)/reaction"
        let key = "emoji:\(emoji)".addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let endpoint: Endpoint<[ChatMessage.Reaction]> = add
            ? .list(path, method: .post, body: ["kind": "emoji", "value": .string(emoji)], key: "reactionList")
            : .list(path + "/" + key, method: .delete, key: "reactionList")
        return try await perform(endpoint)
    }

    /// A chat bubble skin's details.
    public func chatBubble(_ bubbleId: String) async throws -> ChatBubble {
        try await perform(.field("/g/s/chat/chat-bubble/\(bubbleId)", key: "chatBubble"))
    }

    /// Sticker packs the user has turned on, with their stickers.
    /// One sticker pack with its stickers, price and whether you have it.
    public func stickerCollection(_ collectionId: String, ndcId: Int) async throws -> StickerCollection {
        try await perform(.field(APIPath.scope(ndcId) + "/sticker-collection/\(collectionId)",
                                 query: [("includeStickers", "true")], key: "stickerCollection"))
    }

    /// Gets a pack from the store (free or for coins).
    public func purchaseStickerCollection(_ collectionId: String) async throws {
        try await perform(.action(.post, "/g/s/store/purchase", body: ["objectId": .string(collectionId), "objectType": 114]))
    }

    /// Shows an owned pack in your sticker panel.
    public func activateStickerCollection(_ collectionId: String, ndcId: Int) async throws {
        try await perform(.action(.post, APIPath.scope(ndcId) + "/sticker-collection/\(collectionId)/activate", body: [:]))
    }

    public func stickerCollections(ndcId: Int) async throws -> [StickerCollection] {
        try await perform(.list(APIPath.scope(ndcId) + "/sticker-collection",
                                query: [("type", "my-active-collection"), ("includeStickers", "true"), ("start", "0"), ("size", "50")],
                                key: "stickerCollectionList"))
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
