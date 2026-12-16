import AminoKit
import Foundation
import Observation

/// The sticker packs you made: making new ones from pictures, adding and removing stickers,
/// renaming, choosing the icon, asking leaders to share a pack with the community, deleting.
/// Changes show in the sticker panel at once.
@MainActor
@Observable
public final class StickerStudio {
    public struct Progress: Sendable, Equatable {
        public var done: Int
        public var total: Int
    }

    public private(set) var packs: [StickerCollection] = []
    public private(set) var state: LoadState = .idle
    /// Pictures uploaded so far while making or filling a pack.
    public private(set) var progress: Progress?
    /// Packs you asked to share this session (the server doesn't say a request is waiting).
    public private(set) var shareRequested: Set<String> = []
    public let ndcId: Int
    public let library: StickerLibrary
    @ObservationIgnored private let session: AminoSession

    public static let maxStickers = 100

    public init(session: AminoSession, library: StickerLibrary) {
        self.session = session
        self.library = library
        ndcId = library.ndcId
    }

    public var uid: String? { session.uid }

    /// Communities only: global packs are made by AltAmino staff.
    public var canCreate: Bool { ndcId != 0 }

    public func load() async {
        guard !state.isLoading else { return }
        if packs.isEmpty { state = .loading }
        do {
            packs = try await session.client.myStickerCollections().filter { !$0.isMyStickers }
            state = .loaded
        } catch {
            if packs.isEmpty { state = .failed(.wrap(error)) }
        }
    }

    public func pack(_ collectionId: String) -> StickerCollection? {
        packs.first { $0.collectionId == collectionId }
    }

    /// Uploads the pictures and makes the pack in this community. The first picture is its icon
    /// unless another is picked.
    public func create(name: String, summary: String, pictures: [StickerPicture], iconIndex: Int = 0) async throws -> StickerCollection {
        let icons = try await upload(pictures)
        let made = try await session.client.createStickerCollection(
            ndcId: ndcId, name: name, summary: summary, icons: icons, iconIndex: min(max(0, iconIndex), icons.count - 1))
        packs.insert(made, at: 0)
        library.put(made)
        return made
    }

    /// Adds pictures to a pack you made, or to My Stickers.
    public func add(_ pictures: [StickerPicture], to pack: StickerCollection) async throws {
        let client = session.client
        let icons = try await upload(pictures)
        for (index, icon) in icons.enumerated() {
            _ = try await client.addSticker(icon: icon, name: "\(pack.name) \(pack.stickers.count + index + 1)",
                                           to: pack.collectionId, ndcId: scope(pack))
        }
        await refresh(pack)
    }

    public func remove(_ stickerIds: Set<String>, from pack: StickerCollection) async throws {
        guard !stickerIds.isEmpty else { return }
        try await session.client.deleteStickers(Array(stickerIds), from: pack.collectionId, ndcId: scope(pack))
        await refresh(pack)
    }

    public func rename(_ pack: StickerCollection, to name: String, summary: String) async throws {
        let edited = try await session.client.editStickerCollection(pack.collectionId, ndcId: scope(pack), name: name, summary: summary)
        store(edited)
    }

    public func makeIcon(_ sticker: Sticker, of pack: StickerCollection) async throws {
        guard let index = pack.stickers.firstIndex(where: { $0.stickerId == sticker.stickerId }) else { return }
        let edited = try await session.client.editStickerCollection(pack.collectionId, ndcId: scope(pack), iconIndex: index)
        store(edited)
    }

    public func delete(_ pack: StickerCollection) async throws {
        try await session.client.deleteStickerCollection(pack.collectionId, ndcId: scope(pack))
        packs.removeAll { $0.collectionId == pack.collectionId }
        library.removePack(pack.collectionId)
    }

    /// Asks the community's leaders to share the pack with every member.
    public func requestShare(_ pack: StickerCollection) async throws {
        try await session.client.requestStickerShare(pack.collectionId, ndcId: pack.ndcId)
        shareRequested.insert(pack.collectionId)
    }

    // MARK: -

    private func scope(_ pack: StickerCollection) -> Int { pack.isMyStickers ? 0 : pack.ndcId }

    private func upload(_ pictures: [StickerPicture]) async throws -> [URL] {
        progress = Progress(done: 0, total: pictures.count)
        defer { progress = nil }
        var icons: [URL] = []
        for picture in pictures {
            icons.append(try await session.client.uploadSticker(picture.data, contentType: picture.contentType))
            progress?.done = icons.count
        }
        return icons
    }

    private func refresh(_ pack: StickerCollection) async {
        if let fresh = try? await session.client.stickerCollection(pack.collectionId, ndcId: scope(pack)) {
            store(fresh)
        }
    }

    private func store(_ pack: StickerCollection) {
        if let index = packs.firstIndex(where: { $0.collectionId == pack.collectionId }) { packs[index] = pack }
        // The server's copy after an edit says nothing of your panel; it's on (you made it).
        var inPanel = pack
        inPanel.isActivated = true
        library.put(inPanel)
        if shareRequested.contains(pack.collectionId), pack.isShared { shareRequested.remove(pack.collectionId) }
    }
}
