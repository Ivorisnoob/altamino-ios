import AminoKit
import Foundation

/// The chat settings screen: members, Do Not Disturb, pinning and leaving.
@MainActor
@Observable
public final class ChatSettings {
    public let room: ChatRoom
    public private(set) var members: [UserProfile] = []
    public private(set) var membersState: LoadState = .idle
    public private(set) var hasLeft = false
    public private(set) var isWorking = false
    public var actionError: AminoError?

    @ObservationIgnored private let session: AminoSession

    public init(session: AminoSession, room: ChatRoom) {
        self.session = session
        self.room = room
    }

    public var thread: ChatThread? { room.thread }

    /// Members with the host first, then co-hosts, then everyone else as the server orders them.
    public func loadMembers() async {
        guard !membersState.isLoading else { return }
        membersState = .loading
        do {
            let list = try await session.client.chatMembers(ndcId: room.ndcId, threadId: room.threadId)
            let host = thread?.host?.uid
            let coHosts = Set(thread?.coHostIds ?? [])
            members = list.enumerated().sorted { a, b in
                func rank(_ user: UserProfile) -> Int { user.uid == host ? 0 : coHosts.contains(user.uid) ? 1 : 2 }
                return (rank(a.element), a.offset) < (rank(b.element), b.offset)
            }.map(\.element)
            membersState = .loaded
        } catch {
            membersState = .failed(.wrap(error))
        }
    }

    public func setDoNotDisturb(_ on: Bool) async {
        await change(\.doNotDisturb, to: on) { client, ndc, id in try await client.setDoNotDisturb(on, ndcId: ndc, threadId: id) }
    }

    public func setPinned(_ on: Bool) async {
        await change(\.isPinned, to: on) { client, ndc, id in try await client.setPinned(on, ndcId: ndc, threadId: id) }
    }

    /// Whether you can change the chat's background (hosts and co-hosts).
    public var canEditChat: Bool {
        guard let uid = session.uid, let thread else { return false }
        return thread.host?.uid == uid || thread.coHostIds.contains(uid)
    }

    public func setBackground(_ jpeg: Data) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await session.client.setChatBackground(jpeg, ndcId: room.ndcId, threadId: room.threadId)
            if let fresh = try? await session.client.chat(ndcId: room.ndcId, threadId: room.threadId) {
                room.thread = fresh
                session.publish(.threadChanged(fresh))
            }
        } catch {
            actionError = .wrap(error)
        }
    }

    /// Leaves the chat. Returns true once the server agrees.
    @discardableResult
    public func leave() async -> Bool {
        guard !isWorking else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            try await session.client.leaveChat(ndcId: room.ndcId, threadId: room.threadId)
            hasLeft = true
            room.isVisible = false
            session.publish(.left(ndcId: room.ndcId, threadId: room.threadId))
            return true
        } catch {
            actionError = .wrap(error)
            return false
        }
    }

    /// Applies a setting at once, then undoes it if the server refuses.
    private func change(_ key: WritableKeyPath<ChatThread, Bool>, to value: Bool,
                        _ call: @escaping (AminoClient, Int, String) async throws -> Void) async {
        guard var thread = room.thread else { return }
        let before = thread
        thread[keyPath: key] = value
        room.thread = thread
        session.publish(.threadChanged(thread))
        do {
            try await call(session.client, room.ndcId, room.threadId)
        } catch {
            room.thread = before
            session.publish(.threadChanged(before))
            actionError = .wrap(error)
        }
    }
}
