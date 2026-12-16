import AminoKit
import Foundation
import Observation

/// The user's active sticker packs, loaded once per community.
@MainActor
@Observable
public final class StickerLibrary {
    public private(set) var collections: [StickerCollection] = []
    public private(set) var state: LoadState = .idle
    public let ndcId: Int
    @ObservationIgnored private let session: AminoSession

    public init(session: AminoSession, ndcId: Int) {
        self.session = session
        self.ndcId = ndcId
    }

    public func load() async {
        guard !state.isLoading, state != .loaded else { return }
        state = .loading
        do {
            collections = try await session.client.stickerCollections(ndcId: ndcId).filter { !$0.stickers.isEmpty }
            state = .loaded
        } catch {
            state = .failed(.wrap(error))
        }
    }

    /// Adds a pack to your panel: gets it from the store when you don't have it yet, then turns
    /// it on. Returns the pack as it now is.
    public func add(_ pack: StickerCollection) async throws -> StickerCollection {
        let client = session.client
        if !pack.isOwned {
            try await client.purchaseStickerCollection(pack.collectionId)
            if case .coins = pack.price { await session.refreshWallet() }
        }
        try await client.activateStickerCollection(pack.collectionId, ndcId: ndcId)
        let updated = (try? await client.stickerCollection(pack.collectionId, ndcId: ndcId)) ?? pack
        if !collections.contains(where: { $0.collectionId == pack.collectionId }) { collections.insert(updated, at: 0) }
        return updated
    }

    public func pack(_ collectionId: String) async throws -> StickerCollection {
        try await session.client.stickerCollection(collectionId, ndcId: ndcId)
    }
}
