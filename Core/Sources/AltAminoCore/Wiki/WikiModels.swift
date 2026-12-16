import AminoKit
import Foundation
import Observation

/// A community's wiki catalog: its folders and the curated entries at the top.
@MainActor
@Observable
public final class WikiCatalogModel {
    public let ndcId: Int
    public private(set) var catalog: WikiCatalog?
    public private(set) var state: LoadState = .idle
    /// The curated entries shown at the catalog's top.
    public let featured: WikiFolderModel

    @ObservationIgnored private let session: AminoSession

    public init(session: AminoSession, ndcId: Int) {
        self.session = session
        self.ndcId = ndcId
        featured = WikiFolderModel(session: session, ndcId: ndcId, categoryId: WikiCategory.rootId)
    }

    public var folders: [WikiCategory] { catalog?.children(of: WikiCategory.rootId) ?? [] }

    public func load() async {
        guard !state.isLoading else { return }
        state = .loading
        async let entries: Void = featured.load()
        do {
            catalog = try await session.client.wikiCatalog(ndcId: ndcId)
            state = .loaded
        } catch {
            state = .failed(.wrap(error))
        }
        await entries
    }

    public func folder(_ category: WikiCategory) -> WikiFolderModel {
        WikiFolderModel(session: session, ndcId: ndcId, categoryId: category.categoryId)
    }
}

/// The entries in one wiki folder, a page at a time.
@MainActor
@Observable
public final class WikiFolderModel {
    public let ndcId: Int
    public let categoryId: String
    public private(set) var entries: [Post] = []
    public private(set) var state: LoadState = .idle
    public private(set) var canLoadMore = true

    @ObservationIgnored private let session: AminoSession
    private static let pageSize = 24

    public init(session: AminoSession, ndcId: Int, categoryId: String) {
        self.session = session
        self.ndcId = ndcId
        self.categoryId = categoryId
    }

    public func load(more: Bool = false) async {
        guard !state.isLoading, !more || canLoadMore else { return }
        state = .loading
        do {
            let page = try await session.client.wikis(ndcId: ndcId, categoryId: categoryId,
                                                      start: more ? entries.count : 0, size: Self.pageSize)
            if more {
                let known = Set(entries.map(\.id))
                entries += page.posts.filter { !known.contains($0.id) }
            } else {
                entries = page.posts
            }
            canLoadMore = page.posts.count == Self.pageSize
            state = .loaded
        } catch {
            state = .failed(.wrap(error))
        }
    }
}
