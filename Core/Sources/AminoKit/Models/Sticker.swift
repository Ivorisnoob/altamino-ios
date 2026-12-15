import Foundation

/// A sticker pack the user can send from.
public struct StickerCollection: Sendable, Hashable, Identifiable, Decodable {
    public let collectionId: String
    public var name: String
    public var icon: URL?
    public var stickers: [Sticker]

    public var id: String { collectionId }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let id = c.nonEmptyString("collectionId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "collection without id"))
        }
        collectionId = id
        name = c.string("name") ?? ""
        icon = c.url("smallIcon") ?? c.url("icon")
        stickers = c.list("stickerList", of: Sticker.self).filter { $0.icon != nil }
    }
}

public struct Sticker: Sendable, Hashable, Identifiable, Decodable {
    public let stickerId: String
    public var name: String?
    public var icon: URL?
    public var smallIcon: URL?

    public var id: String { stickerId }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let id = c.nonEmptyString("stickerId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "sticker without id"))
        }
        stickerId = id
        name = c.nonEmptyString("name")
        // ndcsticker:// links are Amino's built-in packs, which this app can't draw.
        icon = [c.url("iconV2"), c.url("icon")].compactMap { $0 }.first { $0.scheme?.hasPrefix("http") == true }
        smallIcon = [c.url("smallIconV2"), c.url("smallIcon"), c.url("mediumIcon")].compactMap { $0 }.first { $0.scheme?.hasPrefix("http") == true } ?? icon
    }
}

/// Something to send in a chat.
public enum OutgoingContent: Sendable, Hashable {
    case text(String)
    /// JPEG data.
    case image(Data)
    case sticker(Sticker)
    /// M4A (AAC) data and its length in seconds.
    case voice(Data, duration: Double)
}
