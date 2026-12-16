import AminoKit
import Foundation
import Observation

/// The chats the user is in, in one community (or global chats for ndcId 0), most recent first.
/// Stays current: new messages move their chat to the top, and chats the user was just added to appear.
@MainActor
@Observable
public final class ChatList {
    public let ndcId: Int
    public private(set) var threads: [ChatThread] = []
    public private(set) var state: LoadState = .idle
    public private(set) var canLoadMore = true
    public private(set) var isLoadingMore = false

    @ObservationIgnored private let session: AminoSession
    @ObservationIgnored private var subscription: EventSubscription?
    @ObservationIgnored private var fetchingThreads: Set<String> = []
    private static let pageSize = 50

    init(session: AminoSession, ndcId: Int) {
        self.session = session
        self.ndcId = ndcId
        subscription = session.subscribe { [weak self] event in self?.handle(event) }
    }

    /// Loads the first page, or refreshes it (pull to refresh).
    public func load() async {
        guard !state.isLoading else { return }
        state = .loading
        if threads.isEmpty, let cached = await session.client.cachedJoinedChats(ndcId: ndcId, size: Self.pageSize) {
            threads = cached
        }
        do {
            let page = try await session.client.joinedChats(ndcId: ndcId, start: 0, size: Self.pageSize)
            session.lives.note(page)
            threads = page
            canLoadMore = page.count == Self.pageSize
            state = .loaded
        } catch is CancellationError {
            state = threads.isEmpty ? .idle : .loaded
        } catch {
            state = .failed(.wrap(error))
        }
    }

    public func loadMore() async {
        guard canLoadMore, !isLoadingMore, state == .loaded else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page = try await session.client.joinedChats(ndcId: ndcId, start: threads.count, size: Self.pageSize)
            session.lives.note(page)
            let known = Set(threads.map(\.threadId))
            threads.append(contentsOf: page.filter { !known.contains($0.threadId) })
            canLoadMore = page.count == Self.pageSize
        } catch {
            // Keep what we have; the next scroll tries again.
        }
    }

    private func handle(_ event: CoreEvent) {
        switch event {
        case .realtime(.message(let message)), .sent(let message):
            guard message.ndcId == ndcId else { return }
            apply(message)
        case .read(let ndc, let threadId, let date):
            guard ndc == ndcId, let index = threads.firstIndex(where: { $0.threadId == threadId }) else { return }
            threads[index].lastReadTime = date
        case .threadChanged(let thread):
            guard thread.ndcId == ndcId else { return }
            session.lives.note(CollectionOfOne(thread))
            if let index = threads.firstIndex(where: { $0.threadId == thread.threadId }) {
                threads[index] = thread
            } else if thread.isMember {
                threads.insert(thread, at: threads.firstIndex { !$0.isPinned } ?? threads.count)
            }
            keepPinnedFirst()
        case .left(let ndc, let threadId):
            guard ndc == ndcId else { return }
            threads.removeAll { $0.threadId == threadId }
        case .reconnected:
            Task { await load() }
        default:
            break
        }
    }

    private func apply(_ message: ChatMessage) {
        guard let index = threads.firstIndex(where: { $0.threadId == message.threadId }) else {
            fetchThread(message.threadId)
            return
        }
        var thread = threads[index]
        if let current = thread.lastMessage?.createdTime, current > message.createdTime { return }
        thread.lastMessage = MessageSummary(message)
        thread.lastMessageAuthorName = message.author?.nickname
        thread.latestActivityTime = message.createdTime
        if message.uid == session.uid { thread.lastReadTime = message.createdTime }
        threads.remove(at: index)
        threads.insert(thread, at: thread.isPinned ? 0 : (threads.firstIndex { !$0.isPinned } ?? threads.count))
    }

    /// Pinned chats stay above the rest, each group keeping its order.
    private func keepPinnedFirst() {
        threads = threads.filter(\.isPinned) + threads.filter { !$0.isPinned }
    }

    /// A message arrived for a chat this list doesn't have yet (just invited, or beyond the loaded pages).
    private func fetchThread(_ threadId: String) {
        guard !fetchingThreads.contains(threadId) else { return }
        fetchingThreads.insert(threadId)
        Task {
            defer { fetchingThreads.remove(threadId) }
            guard let thread = try? await session.client.chat(ndcId: ndcId, threadId: threadId), thread.isMember else { return }
            session.lives.note(CollectionOfOne(thread))
            threads.removeAll { $0.threadId == threadId }
            threads.insert(thread, at: 0)
        }
    }
}
