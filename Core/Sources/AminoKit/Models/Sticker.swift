import Foundation

/// A sticker pack the user can send from.
public struct StickerCollection: Sendable, Hashable, Identifiable, Decodable {
    public let collectionId: String
    public var name: String
    public var icon: URL?
    public var stickers: [Sticker]
    public var stickersCount: Int
    /// Who made it, when the server says.
    public var authorName: String?
    /// How it can be had: free, coins or Amino+ (restrictionInfo).
    public var price: StoreItem.Price
    public var isOwned: Bool
    /// Shown in your sticker panel.
    public var isActivated: Bool
    /// Who made it ("uid" in the answer).
    public var creatorId: String?
    /// 1 the global store, 2 your own My Stickers, 3 a pack made in a community.
    public var collectionType: Int
    /// A community pack the leaders approved: every member can add it.
    public var isShared: Bool
    public var summary: String
    /// The community it was made in (0 for global packs).
    public var ndcId: Int

    public var id: String { collectionId }

    /// Your own My Stickers pack, where saved stickers go (an Amino+ perk on AltAmino).
    public var isMyStickers: Bool { collectionType == 2 && collectionId.hasPrefix("personal-") }
    /// The packs you can change: ones you made, and My Stickers.
    public func isMade(by uid: String?) -> Bool { uid != nil && creatorId == uid }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let id = c.nonEmptyString("collectionId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "collection without id"))
        }
        collectionId = id
        name = c.string("name") ?? ""
        icon = c.url("smallIcon") ?? c.url("icon")
        stickers = c.list("stickerList", of: Sticker.self).filter { $0.icon != nil }
        stickersCount = c.int("stickersCount") ?? stickers.count
        authorName = c.object("author")?.nonEmptyString("nickname")
        let restriction = c.object("restrictionInfo")
        switch restriction?.int("restrictType") {
        case 4: price = .coins(restriction?.int("restrictValue") ?? 0)
        case 2: price = .aminoPlus
        default: price = .free
        }
        // Packs in your panel come back without these, but they're yours and on.
        isOwned = c.object("ownershipInfo") != nil || restriction == nil
        isActivated = c.bool("isActivated") ?? true
        creatorId = c.nonEmptyString("uid") ?? c.nonEmptyString("creatorId") ?? c.object("author")?.nonEmptyString("uid")
        collectionType = c.int("collectionType") ?? 1
        isShared = c.bool("isShared") ?? false
        summary = c.string("description") ?? ""
        ndcId = c.int("ndcId") ?? 0
    }
}

public struct Sticker: Sendable, Hashable, Identifiable, Codable {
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

    /// Written in the server's own keys, so a kept copy (recent stickers) reads back the same way.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        try c.encode(stickerId, forKey: AnyKey("stickerId"))
        try c.encodeIfPresent(name, forKey: AnyKey("name"))
        try c.encodeIfPresent(icon?.absoluteString, forKey: AnyKey("icon"))
        try c.encodeIfPresent(smallIcon?.absoluteString, forKey: AnyKey("smallIcon"))
    }
}

extension Sticker {
    /// One of Amino's free emoji stickers.
    public init(emoji: String) {
        stickerId = EmojiSticker.stickerId(for: emoji)
        name = emoji
        icon = nil
        smallIcon = nil
    }

    /// The emoji when this is an emoji sticker.
    public var emoji: String? { EmojiSticker.emoji(from: stickerId) }
}

/// Amino's built-in emoji stickers, free for everyone: the id is "e/" followed by the emoji's
/// UTF-8 bytes in hex ("e/f09f98a7" is 😧), and messages carry "ndcsticker://e/…" as their media.
public enum EmojiSticker {
    public static func stickerId(for emoji: String) -> String {
        "e/" + emoji.utf8.map { String(format: "%02x", $0) }.joined()
    }

    /// The emoji behind "e/…" or "ndcsticker://e/…". The server writes "e/e/…" for emoji longer
    /// than four bytes, so a repeated prefix is accepted.
    public static func emoji(from value: String?) -> String? {
        guard var rest = value?.lowercased() else { return nil }
        if rest.hasPrefix("ndcsticker://") { rest.removeFirst("ndcsticker://".count) }
        guard rest.hasPrefix("e/") else { return nil }
        while rest.hasPrefix("e/") { rest.removeFirst(2) }
        guard !rest.isEmpty, rest.count <= 64, rest.count.isMultiple(of: 2) else { return nil }
        var bytes: [UInt8] = []
        var index = rest.startIndex
        while index < rest.endIndex {
            let next = rest.index(index, offsetBy: 2)
            guard let byte = UInt8(rest[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        return String(bytes: bytes, encoding: .utf8)
    }
}

/// Something to send in a chat.
public enum OutgoingContent: Sendable, Hashable {
    /// Text, and the uids of members it @mentions (they're notified even with the chat muted).
    case text(String, mentions: [String] = [])
    /// JPEG data.
    case image(Data)
    case sticker(Sticker)
    /// M4A (AAC) data and its length in seconds.
    case voice(Data, duration: Double)
}
