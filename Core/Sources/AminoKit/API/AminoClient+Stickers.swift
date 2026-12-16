import Foundation

/// Making sticker packs, and My Stickers. Community packs (made inside a community) are yours at
/// once and reach other members after a leader approves sharing them. My Stickers is one pack per
/// account that saved stickers and pictures go into; AltAmino keeps it for Amino+ members.
extension AminoClient {
    /// Packs you made, in every community.
    public func myStickerCollections() async throws -> [StickerCollection] {
        try await perform(.list("/g/s/sticker-collection",
                                query: [("type", "my-collection"), ("includeStickers", "true"), ("start", "0"), ("size", "100")],
                                key: "stickerCollectionList"))
    }

    /// Uploads a sticker picture (PNG or GIF, so transparency and animation survive).
    public func uploadSticker(_ data: Data, contentType: String) async throws -> URL {
        try await perform(.upload(data, contentType: contentType))
    }

    /// Makes a pack in a community from uploaded pictures; the picture at `iconIndex` is its icon.
    public func createStickerCollection(ndcId: Int, name: String, summary: String, icons: [URL], iconIndex: Int = 0) async throws -> StickerCollection {
        let stickers: [JSONValue] = icons.enumerated().map { index, url in
            .object(["name": .string("\(name) \(index + 1)"), "icon": .string(url.absoluteString)])
        }
        let body: [String: JSONValue] = [
            "name": .string(name),
            "description": .string(summary),
            "stickerList": .array(stickers),
            "iconSourceStickerIndex": .int(iconIndex),
            "collectionType": 3,
        ]
        return try await perform(.field(APIPath.scope(ndcId) + "/sticker-collection", method: .post, body: body, key: "stickerCollection"))
    }

    /// Renames a pack, changes its description or picks another sticker as its icon. Changing a
    /// shared community pack takes it off the community until a leader approves it again.
    public func editStickerCollection(_ collectionId: String, ndcId: Int, name: String? = nil, summary: String? = nil, iconIndex: Int? = nil) async throws -> StickerCollection {
        var body: [String: JSONValue] = [:]
        if let name { body["name"] = .string(name) }
        if let summary { body["description"] = .string(summary) }
        if let iconIndex { body["iconSourceStickerIndex"] = .int(iconIndex) }
        return try await perform(.field(APIPath.scope(ndcId) + "/sticker-collection/\(collectionId)", method: .post, body: body, key: "stickerCollection"))
    }

    public func deleteStickerCollection(_ collectionId: String, ndcId: Int) async throws {
        try await perform(.action(.delete, APIPath.scope(ndcId) + "/sticker-collection/\(collectionId)"))
    }

    /// Adds an uploaded picture to one of your packs (up to 100 stickers).
    public func addSticker(icon: URL, name: String, to collectionId: String, ndcId: Int) async throws -> Sticker {
        try await perform(.field(APIPath.scope(ndcId) + "/sticker-collection/\(collectionId)/stickers", method: .post,
                                 body: ["icon": .string(icon.absoluteString), "name": .string(name)], key: "sticker"))
    }

    public func deleteStickers(_ stickerIds: [String], from collectionId: String, ndcId: Int) async throws {
        try await perform(.action(.post, APIPath.scope(ndcId) + "/sticker-collection/\(collectionId)/stickers/batch-delete",
                                  body: ["stickerIdList": .array(stickerIds.map { .string($0) })]))
    }

    /// Saves a sticker or picture you saw (an AltAmino link) into My Stickers.
    public func saveToMyStickers(icon: URL, name: String) async throws -> Sticker {
        try await perform(.field("/g/s/sticker/save-as", method: .post,
                                 body: ["icon": .string(icon.absoluteString), "name": .string(name)], key: "sticker"))
    }

    /// Asks the community's leaders to share your pack with every member. Asking again while a
    /// request waits is harmless.
    public func requestStickerShare(_ collectionId: String, ndcId: Int) async throws {
        try await perform(.action(.post, APIPath.scope(ndcId) + "/store/share-requests",
                                  body: ["objectId": .string(collectionId), "objectType": 114]))
    }
}

/// Props: giving coins to a post.
extension AminoClient {
    /// Gives `coins` to a post and returns its props afterwards. `transactionId` makes a retry
    /// of the same tap count once.
    public func tip(_ coins: Int, post: Post, transactionId: String) async throws -> TipInfo {
        let context: JSONValue = .object(["transactionId": .string(transactionId)])
        let endpoint: Endpoint<TipInfo> = switch post.kind {
        case .blog:
            .field("/x\(post.ndcId)/s/blog/\(post.postId)/tipping", method: .post,
                   body: ["coins": .int(coins), "tippingContext": context], key: "tipInfo")
        case .wiki:
            .field("/x\(post.ndcId)/s/tipping", method: .post,
                   body: ["coins": .int(coins), "objectId": .string(post.postId), "objectType": 2, "tippingContext": context], key: "tipInfo")
        }
        return try await perform(endpoint)
    }

    /// Who gave a post props, most coins first.
    public func tippers(of post: Post, start: Int = 0, size: Int = 25) async throws -> [Tipper] {
        try await perform(.list("/x\(post.ndcId)/s/\(post.kind.path)/\(post.postId)/tipping/tipped-users",
                                query: [("start", "\(start)"), ("size", "\(size)")], key: "tippedUserList"))
    }
}
