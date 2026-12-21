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

    /// The call's chat is off screen: show the floating window (listeners and speakers alike;
    /// going back from the chat minimizes the voice chat, it doesn't leave it).
    public var showsFloatingWindow: Bool {
        guard let call, !call.isEnded else { return false }
        return !chatsOnScreen.contains(call.threadId)
    }
    /// Chats where the user chose Stop Listening; opening the chat again starts over.
    @ObservationIgnored private var stoppedListening: Set<String> = []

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
        if let call, call.threadId == thread.threadId, !call.isEnded {
            await call.goOnStage()
            return
        }
        let kind = session.lives.status(threadId: thread.threadId).kind
        try await begin(thread, kind: kind == .none ? .voice : kind, start: false)
    }

    /// Opening a chat with a live session puts you in its audience, as in Amino: you hear it
    /// without tapping anything, member or not. JOIN then takes you on stage. Nothing happens
    /// while you're in another chat's session (JOIN there switches) or chose Stop Listening here.
    public func listen(_ thread: ChatThread) async {
        let threadId = thread.threadId
        guard call == nil, !isJoining, chatsOnScreen.contains(threadId), !stoppedListening.contains(threadId),
              session.lives.status(threadId: threadId).isLive else { return }
        isJoining = true
        defer { isJoining = false }
        do {
            try await begin(thread, kind: session.lives.status(threadId: threadId).kind, start: false, asListener: true)
        } catch {
            // Not worth an alert: the bar's JOIN is still there to try again.
            DebugLog.log("live", "couldn't listen in \(threadId.prefix(8)): \(error)")
        }
    }

    /// Stops playing the chat's voice chat while you stay in the chat.
    public func stopListening() async {
        guard let call else { return }
        stoppedListening.insert(call.threadId)
        await call.leave()
    }

    /// Starts (a voice chat or screening room) or joins, telling the user through `notice` when
    /// it fails.
    public func enter(_ thread: ChatThread, starting: Bool, kind: LiveKind = .voice) async {
        guard !isJoining else { return }
        isJoining = true
        defer { isJoining = false }
        do {
            if starting { try await start(kind, in: thread) } else { try await join(thread) }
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
        stoppedListening.remove(threadId)
        // Leaving the chat minimizes its voice chat to the floating window; ✕ there leaves it.
        if call?.threadId == threadId { call?.isChatOnScreen = false }
    }

    /// Whether you're in this chat's session.
    public func isIn(threadId: String) -> Bool {
        call.map { $0.threadId == threadId && !$0.isEnded } ?? false
    }

    private func begin(_ thread: ChatThread, kind: LiveKind, start: Bool, asListener: Bool = false) async throws {
        if isIn(threadId: thread.threadId) { return }
        await call?.leave()
        notice = nil
        stoppedListening.remove(thread.threadId)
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
        try await fresh.begin(start: start, asListener: asListener)
    }
}
