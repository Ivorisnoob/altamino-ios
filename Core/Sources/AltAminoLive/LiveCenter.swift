import AltAminoCore
import AminoKit
import Foundation
import Observation

/// The app's live session: at most one at a time, kept while you move around the app.
@MainActor
@Observable
public final class LiveCenter {
    /// The session you're in.
    public private(set) var call: LiveCall?
    /// Something to tell the user: why a session ended (when it wasn't you leaving) or why
    /// joining failed. The UI clears it.
    public var notice: String?
    /// Starting or joining is under way.
    public private(set) var isJoining = false
    /// Chats on screen right now. The floating window hides while the call's chat is one of them.
    public private(set) var chatsOnScreen: Set<String> = []

    /// The call's chat is off screen: show the floating window.
    public var showsFloatingWindow: Bool {
        guard let call, !call.isEnded else { return false }
        return !chatsOnScreen.contains(call.threadId)
    }

    @ObservationIgnored private let session: AminoSession

    public init(session: AminoSession) {
        self.session = session
    }

    /// Starts a live session in a chat (organizers only) and joins it as a speaker.
    public func start(_ kind: LiveKind = .voice, in thread: ChatThread) async throws {
        try await begin(thread, kind: kind, start: true)
    }

    /// Joins the chat's running session: on stage when the chat lets anyone speak, else as a
    /// listener who can ask to speak.
    public func join(_ thread: ChatThread) async throws {
        let kind = session.lives.status(threadId: thread.threadId).kind
        try await begin(thread, kind: kind == .none ? .voice : kind, start: false)
    }

    /// Starts or joins, telling the user through `notice` when it fails.
    public func enter(_ thread: ChatThread, starting: Bool) async {
        guard !isJoining else { return }
        isJoining = true
        defer { isJoining = false }
        do {
            if starting { try await start(.voice, in: thread) } else { try await join(thread) }
        } catch {
            notice = AminoError.wrap(error).message
        }
    }

    public func leave() async {
        await call?.leave()
    }

    public func chatAppeared(_ threadId: String) {
        chatsOnScreen.insert(threadId)
        if call?.threadId == threadId { call?.isChatOnScreen = true }
    }

    public func chatDisappeared(_ threadId: String) {
        chatsOnScreen.remove(threadId)
        if call?.threadId == threadId { call?.isChatOnScreen = false }
    }

    /// Whether you're in this chat's session.
    public func isIn(threadId: String) -> Bool {
        call.map { $0.threadId == threadId && !$0.isEnded } ?? false
    }

    private func begin(_ thread: ChatThread, kind: LiveKind, start: Bool) async throws {
        if isIn(threadId: thread.threadId) { return }
        await call?.leave()
        notice = nil
        let fresh = LiveCall(session: session, thread: thread, kind: kind)
        fresh.isChatOnScreen = chatsOnScreen.contains(thread.threadId)
        fresh.onNotice = { [weak self, weak fresh] message in
            guard let self, let fresh, self.call === fresh else { return }
            self.notice = message
        }
        fresh.onEnded = { [weak self, weak fresh] reason in
            guard let self, let fresh, self.call === fresh else { return }
            self.call = nil
            if let reason { self.notice = reason }
        }
        call = fresh
        try await fresh.begin(start: start)
    }
}
