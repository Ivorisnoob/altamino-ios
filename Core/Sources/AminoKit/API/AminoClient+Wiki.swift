import Foundation

extension AminoClient {
    /// The community's wiki folders.
    public func wikiCatalog(ndcId: Int) async throws -> WikiCatalog {
        try await perform(.whole("/x\(ndcId)/s/item-category"))
    }

    /// Entries in one folder (or the root's curated entries, or All Entries).
    public func wikis(ndcId: Int, categoryId: String, start: Int = 0, size: Int = 25) async throws -> PostPage {
        try await perform(.whole("/x\(ndcId)/s/item-category/\(categoryId)/list", query: [("start", "\(start)"), ("size", "\(size)")]))
    }

    /// A member's Wikis tab: their own entries and saved ones, pinned first.
    public func userWikis(ndcId: Int, uid: String, start: Int = 0, size: Int = 25) async throws -> [Post] {
        try await perform(.list("/x\(ndcId)/s/item", query: [("type", "user-all"), ("q", uid), ("start", "\(start)"), ("size", "\(size)")], key: "itemList"))
    }

    /// Writes a new wiki entry. It shows on your profile's Wikis; the catalog only gets it once
    /// curators approve a submission.
    public func createWiki(ndcId: Int, title: String, content: String, images: [PostImage], style: WikiStyle) async throws -> Post {
        let (body, media) = try await uploadPostMedia(content: content, images: images)
        return try await perform(.field("/x\(ndcId)/s/item", method: .post, body: [
            "label": .string(title),
            "content": .string(body),
            "mediaList": .array(media),
            "extensions": style.extensions,
            "eventSource": "GlobalComposeMenu",
        ], key: "item"))
    }

    /// Saves someone's approved entry to your Wikis ("Add to My Favorites").
    public func saveWiki(ndcId: Int, itemId: String, uid: String) async throws {
        try await perform(.action(.post, "/x\(ndcId)/s/item/\(itemId)/tag", body: ["destinationUid": .string(uid)]))
    }

    /// Takes a saved entry off your Wikis. Your own entries can't be removed this way.
    public func unsaveWiki(ndcId: Int, itemId: String, uid: String) async throws {
        try await perform(.action(.post, "/x\(ndcId)/s/item-category/\(uid)/item-remove",
                                  body: ["itemIdList": [.string(itemId)], "sourceUid": .string(uid)]))
    }

    /// Asks the curators to add your entry to the catalog. Sending again updates the note.
    public func submitWikiToCatalog(ndcId: Int, itemId: String, message: String) async throws {
        try await perform(.action(.post, "/x\(ndcId)/s/knowledge-base-request",
                                  body: ["itemId": .string(itemId), "message": .string(message)]))
    }
}

/// The wiki-only parts of an entry: its detail rows and background colour.
public struct WikiStyle: Sendable, Hashable {
    public var props: [WikiProperty]
    /// #RRGGBB, or nil for none.
    public var backgroundColor: String?

    public init(props: [WikiProperty] = [], backgroundColor: String? = nil) {
        self.props = props
        self.backgroundColor = backgroundColor
    }

    var extensions: JSONValue {
        var style: [String: JSONValue] = [:]
        // An empty string clears a colour set before (the server only stores strings).
        style["backgroundColor"] = .string(backgroundColor ?? "")
        return [
            "props": .array(props.map { ["title": .string($0.title), "type": .string($0.kind.rawValue), "value": .string($0.value)] }),
            "style": .object(style),
        ]
    }
}
