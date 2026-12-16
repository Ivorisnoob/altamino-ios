import AminoKit
import Foundation
import Observation

/// The store: its sections, the full list behind each, what the user owns and wears, and buying.
@MainActor
@Observable
public final class StoreModel {
    public private(set) var sections: [StoreSection] = []
    public private(set) var state: LoadState = .idle
    /// Every item of a section, once its full list has been opened.
    public private(set) var catalog: [String: [StoreItem]] = [:]
    /// The bubble the user has on in every chat (nil: the default one).
    public private(set) var wornBubbleId: String?

    @ObservationIgnored private let session: AminoSession

    public init(session: AminoSession) {
        self.session = session
    }

    public var coins: Int? { session.coins }
    public var me: UserProfile? { session.me }
    public var wornFrameId: String? { session.me?.avatarFrame?.frameId }

    /// Items the user owns, from everything loaded so far, frames first.
    public var owned: [StoreItem] {
        var seen = Set<String>()
        let all = sections.flatMap(\.preview) + catalog.values.joined()
        return all.filter { $0.isOwned && seen.insert($0.objectId).inserted }
            .sorted { ($0.kind == .avatarFrame ? 0 : 1, $0.name) < ($1.kind == .avatarFrame ? 0 : 1, $1.name) }
    }

    public func isWorn(_ item: StoreItem) -> Bool {
        switch item.kind {
        case .avatarFrame: item.objectId == wornFrameId
        case .chatBubble: item.objectId == wornBubbleId
        case .stickerPack: false
        }
    }

    public func load() async {
        guard !state.isLoading else { return }
        state = .loading
        do {
            async let sections = session.client.storeSections()
            async let bubble = try? session.client.currentChatBubbleId(ndcId: 0)
            async let wallet: Void = session.refreshWallet()
            self.sections = try await sections.filter { $0.count > 0 }
            wornBubbleId = await bubble.flatMap { $0 == ChatBubble.defaultId ? nil : $0 }
            _ = await wallet
            state = .loaded
            // Owned items outside the first six still count for My Items.
            for section in self.sections where catalog[section.groupId] == nil {
                await loadCatalog(section.groupId)
            }
        } catch is CancellationError {
            state = sections.isEmpty ? .idle : .loaded
        } catch {
            state = .failed(.wrap(error))
        }
    }

    /// The whole list of one section (the server pages it).
    public func loadCatalog(_ groupId: String) async {
        let page = 50
        var all: [StoreItem] = []
        do {
            while true {
                let batch = try await session.client.storeItems(groupId: groupId, start: all.count, size: page)
                all += batch
                if batch.count < page || all.count >= 1000 { break }
            }
            catalog[groupId] = all
        } catch {
            if catalog[groupId] == nil { catalog[groupId] = sections.first { $0.groupId == groupId }?.preview }
        }
    }

    /// Buys an item. Throws AminoError (APICode.notEnoughCoins and so on).
    public func purchase(_ item: StoreItem) async throws {
        var bought = try await session.client.purchase(item)
        bought.isOwned = true
        replace(bought)
        await session.refreshWallet()
    }

    /// Puts an owned frame or bubble on everywhere; nil for the kind takes it off.
    public func wear(_ item: StoreItem?, kind: StoreItem.Kind) async throws {
        let id = item?.objectId
        switch kind {
        case .avatarFrame:
            try await session.client.applyAvatarFrame(id, ndcId: 0, applyToAll: true)
            await session.loadMe()
        case .chatBubble:
            // Bubbles are set per community: global chats plus every joined community.
            let client = session.client
            let communities = (try? await client.joinedCommunities()) ?? []
            try await client.applyChatBubble(id, ndcId: 0, threadId: nil, applyToAll: true)
            await withTaskGroup(of: Void.self) { group in
                for community in communities {
                    group.addTask { try? await client.applyChatBubble(id, ndcId: community.ndcId, threadId: nil, applyToAll: true) }
                }
            }
            wornBubbleId = id
        case .stickerPack:
            break
        }
    }

    private func replace(_ item: StoreItem) {
        for index in sections.indices {
            if let i = sections[index].preview.firstIndex(where: { $0.objectId == item.objectId }) {
                sections[index].preview[i] = item
            }
        }
        let group = item.kind.groupId
        if let i = catalog[group]?.firstIndex(where: { $0.objectId == item.objectId }) {
            catalog[group]?[i] = item
        }
    }
}
