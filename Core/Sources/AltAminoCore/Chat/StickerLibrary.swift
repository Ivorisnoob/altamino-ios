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
}
