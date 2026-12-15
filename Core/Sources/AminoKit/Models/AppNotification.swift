import Foundation

/// An entry in the notifications list (follows, wall comments, likes, chat invites…).
public struct AppNotification: Sendable, Hashable, Identifiable, Decodable {
    public let notificationId: String
    public var type: Int
    public var ndcId: Int
    public var who: UserProfile?
    public var objectId: String?
    public var objectType: Int?
    /// The post, chat or comment text the notification is about.
    public var objectText: String?
    public var parentId: String?
    public var createdTime: Date

    public var id: String { notificationId }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let id = c.nonEmptyString("notificationId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "notification without id"))
        }
        notificationId = id
        type = c.int("type") ?? 0
        ndcId = c.int("ndcId") ?? c.int("contextNdcId") ?? 0
        who = c.value("operator", UserProfile.self) ?? c.value("author", UserProfile.self)
        objectId = c.nonEmptyString("objectId")
        objectType = c.int("objectType")
        objectText = c.nonEmptyString("objectText")
        parentId = c.nonEmptyString("parentId")
        createdTime = c.date("createdTime") ?? .distantPast
    }

    /// What happened, without the person's name ("started following you").
    public var summary: String {
        switch type {
        case 1: "started following you"
        case 2: "invited you"
        case 3: objectType == 0 || parentId != nil && objectType == nil ? "commented on your wall" : "commented"
        case 4: "quoted your comment"
        case 9: objectType == 3 ? "liked your comment" : "liked your post"
        case 11: "reposted your post"
        case 26: "posted a new blog"
        case 27: "posted a new wiki"
        case 28: "started a chat"
        case 29, 31: "started a voice chat"
        case 30, 32: "started a video chat"
        case 34, 35: "started an avatar chat"
        case 36: "gave you a custom title"
        case 37, 38: "started a screening room"
        case 55: "tipped you"
        case 57: "thanked you for your tip"
        case 60: "joined your fan club"
        case 69: "approved your request to join"
        default: "sent you a notification"
        }
    }
}
