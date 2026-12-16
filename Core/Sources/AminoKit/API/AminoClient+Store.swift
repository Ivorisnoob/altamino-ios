import Foundation

/// The store: browsing, buying, and putting on frames and bubbles.
extension AminoClient {
    public func storeSections() async throws -> [StoreSection] {
        try await perform(.list("/g/s/store/sections", key: "storeSectionList"))
    }

    public func storeItems(groupId: String, start: Int = 0, size: Int = 30) async throws -> [StoreItem] {
        try await perform(.list("/g/s/store/items", query: [("sectionGroupId", groupId), ("start", "\(start)"), ("size", "\(size)")],
                                key: "storeItemList"))
    }

    /// Buys an item (or claims a free one) and returns it as owned.
    public func purchase(_ item: StoreItem) async throws -> StoreItem {
        try await perform(.field("/g/s/store/purchase", method: .post,
                                 body: ["objectId": .string(item.objectId), "objectType": .int(item.kind.rawValue)], key: "storeItem"))
    }

    /// The bubble the user has on for all chats in a community (nil: the default bubble).
    public func currentChatBubbleId(ndcId: Int) async throws -> String? {
        try await perform(Endpoint<String?>(.get, APIPath.scope(ndcId) + "/chat/chat-bubble", query: [("start", "0"), ("size", "1")]) { data in
            try ResponseReader.decode(data).nonEmptyString("allChatsBubbleId")
        })
    }

    /// Wears a frame (nil takes it off) in one community, or everywhere with applyToAll.
    public func applyAvatarFrame(_ frameId: String?, ndcId: Int, applyToAll: Bool) async throws {
        try await perform(.action(.post, APIPath.scope(ndcId) + "/avatar-frame/apply",
                                  body: ["frameId": frameId.map(JSONValue.string) ?? .null, "applyToAll": .int(applyToAll ? 1 : 0)]))
    }

    /// Uses a bubble (nil goes back to the default) in one chat, or in every chat of the community with applyToAll.
    public func applyChatBubble(_ bubbleId: String?, ndcId: Int, threadId: String?, applyToAll: Bool) async throws {
        var body: [String: JSONValue] = ["bubbleId": bubbleId.map(JSONValue.string) ?? .null, "applyToAll": .int(applyToAll ? 1 : 0)]
        if let threadId { body["threadId"] = .string(threadId) }
        try await perform(.action(.post, APIPath.scope(ndcId) + "/chat/thread/apply-bubble", body: body))
    }
}
