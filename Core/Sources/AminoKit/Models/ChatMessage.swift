import Foundation

/// One chat message. `type` 0 is a normal message; other types are joins, leaves, calls and so on.
public struct ChatMessage: Sendable, Hashable, Identifiable, Decodable {
    public let messageId: String
    public var threadId: String
    public var ndcId: Int
    public var uid: String?
    public var author: UserProfile?
    public var content: String?
    public var type: Int
    /// 0 text, 100 image, 103 YouTube, 110 voice note, 113 sticker.
    public var mediaType: Int
    public var mediaURL: URL?
    public var createdTime: Date
    /// The sender's own id for the message, echoed back so a client can match its pending copy.
    public var clientRefId: Int?
    public var stickerURL: URL?
    /// Set for Amino's free emoji stickers, which have no picture to download.
    public var stickerEmoji: String?
    /// The pack a custom sticker comes from.
    public var stickerCollectionId: String?
    /// Changed after it was sent.
    public var isEdited = false
    /// Members the message @mentions.
    public var mentionedUids: [String] = []
    public var replyTo: ReplyPreview?
    public var isHidden: Bool
    /// Emoji and sticker reactions, one entry per distinct reaction.
    public var reactions: [Reaction]
    /// Voice notes: length in seconds.
    public var duration: Double?
    /// The sender's chat bubble skin (nil or the default id for the plain bubble).
    public var bubbleId: String?

    /// A YouTube message's video id (mediaValue "ytv://<id>").
    public var youtubeId: String? {
        guard mediaType == 103, let url = mediaURL, url.scheme == "ytv" else { return nil }
        let id = url.host() ?? url.absoluteString.replacingOccurrences(of: "ytv://", with: "")
        return id.isEmpty ? nil : id
    }

    public var isVoiceNote: Bool { mediaType == 110 }
    /// Plain text you can change after sending (not media, stickers or system notices).
    public var isEditableText: Bool { type == 0 && mediaType == 0 && !(content ?? "").isEmpty }
    public var isVideo: Bool { type == 4 }

    public struct Reaction: Sendable, Hashable, Decodable, Identifiable {
        /// "emoji:😂" or "sticker:<id>".
        public var key: String
        /// "emoji" or "sticker".
        public var kind: String
        public var value: String
        public var icon: URL?
        public var count: Int
        /// You reacted with this.
        public var isMine: Bool

        public var id: String { key }

        /// The emoji to show: an emoji reaction, or an emoji sticker used as a reaction.
        public var emoji: String? { kind == "emoji" ? value : EmojiSticker.emoji(from: value) }

        public init(emoji: String, count: Int, isMine: Bool) {
            key = "emoji:\(emoji)"
            kind = "emoji"
            value = emoji
            self.count = count
            self.isMine = isMine
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            guard let kind = c.nonEmptyString("kind"), let value = c.nonEmptyString("value") else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "reaction without kind"))
            }
            self.kind = kind
            self.value = value
            key = c.nonEmptyString("key") ?? "\(kind):\(value)"
            icon = c.url("icon")
            count = c.int("count") ?? 1
            isMine = c.bool("selected") ?? false
        }
    }

    public var id: String { messageId }

    private struct Mention: Decodable {
        let uid: String
    }

    /// Normal chat content (text, media, stickers), as opposed to system notices.
    public var isRegular: Bool { type == 0 || type == 2 || type == 3 || type == 4 }

    public struct ReplyPreview: Sendable, Hashable, Decodable {
        public var messageId: String?
        public var nickname: String?
        public var content: String?
        public var mediaURL: URL?
        public var mediaType: Int

        /// The emoji of a quoted emoji sticker.
        public var stickerEmoji: String? { mediaType == 113 ? EmojiSticker.emoji(from: mediaURL?.absoluteString) : nil }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            mediaType = c.int("mediaType") ?? 0
            messageId = c.nonEmptyString("messageId")
            nickname = c.object("author")?.string("nickname")
            content = c.string("content")
            mediaURL = c.url("mediaValue")
        }
    }

    public init(
        messageId: String, threadId: String, ndcId: Int, author: UserProfile?, content: String?,
        type: Int = 0, mediaType: Int = 0, mediaURL: URL? = nil, stickerURL: URL? = nil, stickerEmoji: String? = nil,
        duration: Double? = nil, createdTime: Date, clientRefId: Int?
    ) {
        self.mediaURL = mediaURL
        self.stickerURL = stickerURL
        self.stickerEmoji = stickerEmoji
        self.duration = duration
        reactions = []
        self.messageId = messageId
        self.threadId = threadId
        self.ndcId = ndcId
        uid = author?.uid
        self.author = author
        self.content = content
        self.type = type
        self.mediaType = mediaType
        self.createdTime = createdTime
        self.clientRefId = clientRefId
        isHidden = false
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let id = c.nonEmptyString("messageId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "message without messageId"))
        }
        messageId = id
        threadId = c.string("threadId") ?? ""
        ndcId = c.int("ndcId") ?? 0
        uid = c.nonEmptyString("uid")
        author = c.value("author", UserProfile.self)
        content = c.string("content")
        type = c.int("type") ?? 0
        mediaType = c.int("mediaType") ?? 0
        mediaURL = c.url("mediaValue")
        createdTime = c.date("createdTime") ?? .distantPast
        clientRefId = c.int("clientRefId").flatMap { $0 == 0 ? nil : $0 }
        isHidden = c.bool("isHidden") ?? false
        let extensions = c.object("extensions")
        let sticker = extensions?.object("sticker")
        stickerURL = sticker?.url("iconV2") ?? sticker?.url("icon") ?? (mediaType == 113 ? mediaURL : nil)
        stickerCollectionId = sticker?.nonEmptyString("stickerCollectionId") ?? sticker?.object("stickerCollectionSummary")?.nonEmptyString("collectionId")
        stickerEmoji = mediaType == 113
            ? EmojiSticker.emoji(from: extensions?.string("originalStickerId") ?? sticker?.string("stickerId") ?? mediaURL?.absoluteString)
            : nil
        replyTo = extensions?.value("replyMessage", ReplyPreview.self)
        reactions = extensions?.list("reactionSummary", of: Reaction.self) ?? []
        duration = extensions?.double("duration")
        bubbleId = c.nonEmptyString("chatBubbleId")
        isEdited = c.bool("isEdited") ?? false
        mentionedUids = (extensions?.list("mentionedArray", of: Mention.self) ?? []).map(\.uid)
    }

    public static func == (a: Self, b: Self) -> Bool {
        a.messageId == b.messageId && a.content == b.content && a.isHidden == b.isHidden && a.author == b.author
            && a.reactions == b.reactions && a.mediaURL == b.mediaURL
    }
    public func hash(into h: inout Hasher) { h.combine(messageId) }
}

/// One page of chat history, newest first.
public struct MessagePage: Sendable, Decodable {
    public var messages: [ChatMessage]
    /// Pass back to get the next (older) page; nil at the start of the chat.
    public var nextPageToken: String?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        messages = c.list("messageList", of: ChatMessage.self)
        nextPageToken = c.object("paging")?.nonEmptyString("nextPageToken")
    }
}
