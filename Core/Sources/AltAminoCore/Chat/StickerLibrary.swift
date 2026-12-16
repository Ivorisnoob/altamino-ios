import AminoKit
import Foundation
import Observation

/// The user's sticker panel for one community: their active packs (My Stickers first), the
/// stickers they used lately, and saving stickers and pictures into My Stickers.
@MainActor
@Observable
public final class StickerLibrary {
    public private(set) var collections: [StickerCollection] = []
    public private(set) var state: LoadState = .idle
    /// Last used first. Kept on the device, per account and community.
    public private(set) var recents: [Sticker] = []
    public let ndcId: Int
    @ObservationIgnored private let session: AminoSession
    private static let recentLimit = 24

    public init(session: AminoSession, ndcId: Int) {
        self.session = session
        self.ndcId = ndcId
        recents = Self.loadRecents(key: recentsKey)
    }

    /// Your My Stickers pack. The server only hands it out where the account may use it
    /// (Amino+ on AltAmino), so its absence means saving stickers isn't available.
    public var myStickers: StickerCollection? { collections.first(where: \.isMyStickers) }

    public func load() async {
        guard !state.isLoading, state != .loaded else { return }
        await fetch()
    }

    /// Loads again even when loaded (after packs changed elsewhere).
    public func reload() async {
        guard !state.isLoading else { return }
        await fetch()
    }

    private func fetch() async {
        if collections.isEmpty { state = .loading }
        do {
            let all = try await session.client.stickerCollections(ndcId: ndcId)
            // My Stickers stays even while empty, so there's somewhere to add the first one.
            let mine = all.filter(\.isMyStickers)
            collections = mine + all.filter { !$0.isMyStickers && !$0.stickers.isEmpty }
            state = .loaded
        } catch {
            if collections.isEmpty { state = .failed(.wrap(error)) }
        }
    }

    // MARK: Recent

    public func noteUsed(_ sticker: Sticker) {
        recents.removeAll { $0.stickerId == sticker.stickerId }
        recents.insert(sticker, at: 0)
        if recents.count > Self.recentLimit { recents.removeLast(recents.count - Self.recentLimit) }
        if let data = try? JSONEncoder().encode(recents) { UserDefaults.standard.set(data, forKey: recentsKey) }
    }

    private var recentsKey: String { "stickers.recent.\(session.uid ?? "-").\(ndcId)" }

    private static func loadRecents(key: String) -> [Sticker] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Sticker].self, from: data)) ?? []
    }

    // MARK: My Stickers

    /// Whether a picture is already in My Stickers.
    public func isInMyStickers(_ icon: URL) -> Bool {
        myStickers?.stickers.contains { $0.icon == icon || $0.smallIcon == icon } ?? false
    }

    /// Saves a sticker or picture seen in a chat into My Stickers.
    public func saveToMyStickers(_ icon: URL, name: String?) async throws {
        guard !isInMyStickers(icon) else { return }
        let sticker = try await session.client.saveToMyStickers(icon: icon, name: name ?? "Sticker")
        appendToMyStickers([sticker])
    }

    /// Adds pictures from the photo library to My Stickers.
    public func addToMyStickers(_ pictures: [StickerPicture], progress: ((Int) -> Void)? = nil) async throws {
        guard let pack = myStickers else { return }
        let client = session.client
        var added: [Sticker] = []
        defer { appendToMyStickers(added) }
        for (index, picture) in pictures.enumerated() {
            let url = try await client.uploadSticker(picture.data, contentType: picture.contentType)
            added.append(try await client.addSticker(icon: url, name: "Sticker", to: pack.collectionId, ndcId: 0))
            progress?(index + 1)
        }
    }

    public func removeFromMyStickers(_ stickers: [Sticker]) async throws {
        guard let pack = myStickers, !stickers.isEmpty else { return }
        let ids = Set(stickers.map(\.stickerId))
        try await session.client.deleteStickers(Array(ids), from: pack.collectionId, ndcId: 0)
        update(pack.collectionId) { $0.stickers.removeAll { ids.contains($0.stickerId) }; $0.stickersCount = $0.stickers.count }
        recents.removeAll { ids.contains($0.stickerId) }
    }

    private func appendToMyStickers(_ stickers: [Sticker]) {
        guard !stickers.isEmpty, let pack = myStickers else { return }
        update(pack.collectionId) { $0.stickers += stickers; $0.stickersCount = $0.stickers.count }
    }

    private func update(_ collectionId: String, _ change: (inout StickerCollection) -> Void) {
        guard let index = collections.firstIndex(where: { $0.collectionId == collectionId }) else { return }
        change(&collections[index])
    }

    // MARK: Packs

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
        put(updated)
        return updated
    }

    public func pack(_ collectionId: String) async throws -> StickerCollection {
        try await session.client.stickerCollection(collectionId, ndcId: ndcId)
    }

    /// A pack changed (one you made or edited): shows it as it now is.
    public func put(_ pack: StickerCollection) {
        if let index = collections.firstIndex(where: { $0.collectionId == pack.collectionId }) {
            if pack.stickers.isEmpty && !pack.isMyStickers { collections.remove(at: index) } else { collections[index] = pack }
        } else if !pack.stickers.isEmpty {
            collections.insert(pack, at: myStickers == nil ? 0 : 1)
        }
    }

    public func removePack(_ collectionId: String) {
        collections.removeAll { $0.collectionId == collectionId }
    }
}

/// A picture ready to become a sticker: PNG keeps transparency, GIF keeps animation.
public struct StickerPicture: Sendable, Hashable {
    public var data: Data
    public var contentType: String

    public init(data: Data, contentType: String) {
        self.data = data
        self.contentType = contentType
    }
}
