import AminoKit
import Foundation
import Observation

/// What's live in each chat, for the whole app. Three sources keep it current:
/// - chat lists and chat details (each chat carries the server's live state, `ChatThread.liveKind`),
/// - the "voice chat started/ended" messages the server sends to a chat's members,
/// - the websocket's live frames for chats that are followed: on screen (`ChatRoom`) or the one
///   you're in. Those are the most precise (members included), so lists don't override them.
@MainActor
@Observable
public final class LiveBoard {
    public struct Status: Sendable, Equatable {
        public var kind: LiveKind = .none
        public var members: [LiveMember] = []
        /// People waiting for a host to let them speak.
        public var speakRequests: [UserProfile] = []
        /// A screening room's playlist, once known.
        public var playlist: ScreeningPlaylist?

        public var isLive: Bool { kind != .none }
        public var speakers: [LiveMember] { members.filter { $0.role == .speaker } }
        public var listeners: [LiveMember] { members.filter { $0.role != .speaker } }
    }

    public private(set) var statuses: [String: Status] = [:] {
        didSet { syncKinds() }
    }
    /// Just the kind of each chat the board knows about (`.none` when it's known not to be live),
    /// kept apart from `statuses` so list rows only redraw when a chat goes live or ends, not
    /// every time someone joins a voice chat.
    public private(set) var liveKinds: [String: LiveKind] = [:]
    /// The chat whose live session this app is in, if any. Set by the call.
    public var joinedThreadId: String?
    /// Chats whose live frames this app is receiving (entered on the websocket).
    @ObservationIgnored private var followed: Set<String> = []

    public init() {}

    public func status(threadId: String) -> Status {
        statuses[threadId] ?? Status()
    }

    /// What's live in a chat a list shows: the freshest word on it, else what the list said.
    public func kind(of thread: ChatThread) -> LiveKind {
        liveKinds[thread.threadId] ?? thread.liveKind
    }

    // MARK: - Sources

    /// Chats as the server just described them (a list page, chat details). Ignored for chats
    /// followed on the websocket, whose live frames are newer.
    public func note(_ threads: some Sequence<ChatThread>) {
        var next = statuses
        for thread in threads where !isFollowed(thread.threadId) {
            var status = next[thread.threadId] ?? Status()
            guard status.kind != thread.liveKind else {
                if next[thread.threadId] == nil { next[thread.threadId] = status }
                continue
            }
            if thread.liveKind == .none {
                status = Status()
            } else {
                status.kind = thread.liveKind
            }
            next[thread.threadId] = status
        }
        if next != statuses { statuses = next }
    }

    /// The server's "voice chat started / ended" chat messages (types 107-115).
    func note(_ message: ChatMessage) {
        guard let started = Self.liveMessageKinds[message.type], !isFollowed(message.threadId) else { return }
        var status = statuses[message.threadId] ?? Status()
        if let started {
            status.kind = started
        } else {
            status = Status()
        }
        statuses[message.threadId] = status
    }

    /// Chat message types the server posts when a live session starts (its kind) or ends (nil).
    static let liveMessageKinds: [Int: LiveKind?] = [
        107: .voice, 108: .video, 109: .avatar, 114: .screening,
        110: nil, 111: nil, 112: nil, 115: nil,
    ]

    /// A chat on screen started or stopped receiving live frames.
    func follow(_ following: Bool, threadId: String) {
        if following { followed.insert(threadId) } else { followed.remove(threadId) }
    }

    private func isFollowed(_ threadId: String) -> Bool {
        followed.contains(threadId) || joinedThreadId == threadId
    }

    // MARK: - The websocket (followed chats)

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
        case .playlist(_, let playlist):
            status.playlist = playlist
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

    /// A screening room's playlist from a fetch, or as this app just set it.
    public func setPlaylist(_ playlist: ScreeningPlaylist?, threadId: String) {
        guard var status = statuses[threadId], status.playlist != playlist else { return }
        status.playlist = playlist
        statuses[threadId] = status
    }

    /// Adds or updates this app's own member entry.
    public func upsert(_ member: LiveMember, threadId: String) {
        apply(.memberJoined(threadId: threadId, member))
    }

    private func syncKinds() {
        var kinds: [String: LiveKind] = [:]
        for (threadId, status) in statuses { kinds[threadId] = status.kind }
        if kinds != liveKinds { liveKinds = kinds }
    }
}
