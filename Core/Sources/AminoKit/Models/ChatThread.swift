import Foundation

/// A chat: a private conversation, a group, or a public chat.
public struct ChatThread: Sendable, Hashable, Identifiable, Decodable {
    public enum Kind: Int, Sendable {
        case privateChat = 0, group = 1, publicChat = 2
    }

    public let threadId: String
    public var ndcId: Int
    public var kind: Kind
    public var title: String?
    public var icon: URL?
    /// The chat's description.
    public var content: String?
    public var membersCount: Int
    public var host: UserProfile?
    /// Up to a few members, enough to name and picture a private chat.
    public var membersSummary: [UserProfile]
    public var lastMessage: MessageSummary?
    public var latestActivityTime: Date?
    public var lastReadTime: Date?
    public var background: URL?
    /// Whether the signed-in user is a member (the server's membershipStatus 1).
    public var isMember: Bool
    /// Co-hosts, who get a "Co-host" tag next to their name.
    public var coHostIds: [String]
    /// Do Not Disturb (the server's alertOption 2).
    public var doNotDisturb: Bool
    /// Pinned to the top of "My Chats".
    public var isPinned: Bool
    /// Only hosts can talk.
    public var isViewOnly: Bool
    /// Who sent the last message, when known (from the members summary or a live message).
    public var lastMessageAuthorName: String?
    /// The live session the server last recorded for the chat. It can be stale: entering the chat
    /// over the websocket gives the real state.
    public var liveKind: LiveKind
    /// Who may go on stage in the chat's voice chats (the server's vvChatJoinType).
    public var stageAccess: StageAccess
    /// Listeners must ask a host before they can speak.
    public var speakersNeedApproval: Bool { stageAccess != .open }

    public var id: String { threadId }

    public var hasUnread: Bool {
        guard let latestActivityTime else { return false }
        guard let lastReadTime else { return true }
        return latestActivityTime > lastReadTime
    }

    /// The title to show: the chat title, or the other person's name in a private chat.
    public func displayTitle(me: String?) -> String {
        if let title, !title.isEmpty { return title }
        return membersSummary.first { $0.uid != me }?.nickname ?? host?.nickname ?? ""
    }

    /// The picture to show: the other person's avatar in a private chat, the chat icon otherwise.
    public func displayIcon(me: String?) -> URL? {
        if kind == .privateChat { return membersSummary.first { $0.uid != me }?.icon ?? icon ?? host?.icon }
        return icon ?? host?.icon
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let id = c.nonEmptyString("threadId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "thread without threadId"))
        }
        threadId = id
        ndcId = c.int("ndcId") ?? 0
        kind = Kind(rawValue: c.int("type") ?? 0) ?? .group
        title = c.nonEmptyString("title")
        icon = c.url("icon")
        content = c.nonEmptyString("content")
        membersCount = c.int("membersCount") ?? 0
        host = c.value("author", UserProfile.self)
        membersSummary = c.list("membersSummary", of: UserProfile.self)
        lastMessage = c.value("lastMessageSummary", MessageSummary.self)
        latestActivityTime = c.date("latestActivityTime")
        lastReadTime = c.date("lastReadTime")
        background = c.object("extensions")?.value("bm", MediaItem.self)?.url
        isMember = (c.int("membershipStatus") ?? 0) == 1
        coHostIds = c.object("extensions")?.value("coHost", [String].self) ?? []
        doNotDisturb = c.int("alertOption") == 2
        isPinned = c.bool("isPinned") ?? false
        isViewOnly = c.object("extensions")?.bool("viewOnly") ?? false
        liveKind = c.object("extensions")?.int("channelType").flatMap(LiveKind.init(rawValue:)) ?? .none
        stageAccess = StageAccess(rawValue: c.object("extensions")?.int("vvChatJoinType") ?? 1) ?? .open
        if let uid = lastMessage?.uid {
            lastMessageAuthorName = membersSummary.first { $0.uid == uid }?.nickname
                ?? (host?.uid == uid ? host?.nickname : nil)
        }
    }

    public var isPublic: Bool { kind == .publicChat }

    /// Whether this user can start a live session or run one: the host, co-hosts, and both people
    /// in a private chat.
    public func isOrganizer(_ uid: String?) -> Bool {
        guard let uid else { return false }
        return kind == .privateChat || host?.uid == uid || coHostIds.contains(uid)
    }

    public static func == (a: Self, b: Self) -> Bool {
        a.threadId == b.threadId && a.lastMessage == b.lastMessage && a.latestActivityTime == b.latestActivityTime
            && a.lastReadTime == b.lastReadTime && a.title == b.title && a.icon == b.icon && a.membersCount == b.membersCount
    }
    public func hash(into h: inout Hasher) { h.combine(threadId) }
}

/// The last message of a chat, as shown in chat lists.
public struct MessageSummary: Sendable, Hashable, Decodable {
    public var messageId: String?
    public var uid: String?
    public var content: String?
    public var type: Int
    public var mediaType: Int
    public var createdTime: Date?
    public var stickerEmoji: String?

    public init(_ message: ChatMessage) {
        stickerEmoji = message.stickerEmoji
        messageId = message.messageId
        uid = message.uid
        content = message.content
        type = message.type
        mediaType = message.mediaType
        createdTime = message.createdTime
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        messageId = c.nonEmptyString("messageId")
        uid = c.nonEmptyString("uid")
        content = c.string("content")
        type = c.int("type") ?? 0
        mediaType = c.int("mediaType") ?? 0
        createdTime = c.date("createdTime")
        stickerEmoji = mediaType == 113 ? EmojiSticker.emoji(from: c.string("mediaValue")) : nil
    }
}
