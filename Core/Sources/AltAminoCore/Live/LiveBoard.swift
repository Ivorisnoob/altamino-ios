import AminoKit
import Foundation
import Observation

/// What's live in each chat, kept from the websocket. A chat only reports it while it's entered
/// (`ChatRoom` does that while the chat is on screen) or while you're in its live session.
@MainActor
@Observable
public final class LiveBoard {
    public struct Status: Sendable, Equatable {
        public var kind: LiveKind = .none
        public var members: [LiveMember] = []
        /// People waiting for a host to let them speak.
        public var speakRequests: [UserProfile] = []

        public var isLive: Bool { kind != .none }
        public var speakers: [LiveMember] { members.filter { $0.role == .speaker } }
        public var listeners: [LiveMember] { members.filter { $0.role != .speaker } }
    }

    public private(set) var statuses: [String: Status] = [:]
    /// The chat whose live session this app is in, if any. Set by the call.
    public var joinedThreadId: String?

    public func status(threadId: String) -> Status {
        statuses[threadId] ?? Status()
    }

    /// Sets a chat's members from a fresh fetch. An empty list means nothing is live: the server
    /// ends a session as soon as its last speaker leaves.
    public func update(threadId: String, members: [LiveMember], kind: LiveKind?) {
        var status = statuses[threadId] ?? Status()
        status.members = members
        if members.isEmpty {
            status = Status()
        } else if let kind, kind != .none {
            status.kind = kind
        } else if status.kind == .none {
            status.kind = .voice
        }
        statuses[threadId] = status
    }

    /// This app started a session.
    public func started(_ kind: LiveKind, threadId: String) {
        statuses[threadId, default: Status()].kind = kind
    }

    func apply(_ event: LiveEvent) {
        let threadId = event.threadId
        var status = statuses[threadId] ?? Status()
        switch event {
        case .members(_, let members):
            status.members = members
            if members.isEmpty { status = Status() } else if status.kind == .none { status.kind = .voice }
        case .memberJoined(_, let member):
            if let index = status.members.firstIndex(where: { $0.uid == member.uid }) {
                status.members[index] = member
            } else {
                status.members.append(member)
            }
            status.speakRequests.removeAll { $0.uid == member.uid && member.role == .speaker }
            if status.kind == .none { status.kind = .voice }
        case .memberLeft(_, let uid):
            status.members.removeAll { $0.uid == uid }
            status.speakRequests.removeAll { $0.uid == uid }
        case .kindChanged(_, let kind):
            if kind == .none { status = Status() } else { status.kind = kind }
        case .ended:
            status = Status()
        case .speakRequests(_, let people):
            status.speakRequests = people
        case .movedToListeners, .speakApproved:
            return
        }
        statuses[threadId] = status
    }

    /// Updates one member's role locally (after this app changed it).
    public func setRole(_ role: LiveRole, uid: String, threadId: String) {
        guard var status = statuses[threadId], let index = status.members.firstIndex(where: { $0.uid == uid }) else { return }
        if role == .none {
            status.members.remove(at: index)
        } else {
            status.members[index].role = role
        }
        statuses[threadId] = status
    }

    /// Adds or updates this app's own member entry.
    public func upsert(_ member: LiveMember, threadId: String) {
        apply(.memberJoined(threadId: threadId, member))
    }
}
