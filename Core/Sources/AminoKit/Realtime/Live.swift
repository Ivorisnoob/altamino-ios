import Foundation

/// The kind of live session running in a chat (the server's channelType).
public enum LiveKind: Int, Sendable, Hashable {
    case none = 0
    case voice = 1
    case avatar = 3
    case video = 4
    case screening = 5

    /// What people call it: "voice chat", "screening room".
    public var name: String {
        switch self {
        case .screening: "screening room"
        case .video: "video chat"
        case .avatar: "avatar chat"
        default: "voice chat"
        }
    }
}

/// Where someone is in a chat's live session (the server's joinRole).
public enum LiveRole: Int, Sendable, Hashable {
    /// Not in it.
    case none = 0
    /// On stage: can talk.
    case speaker = 1
    /// Listening.
    case listener = 2
}

/// Who may go on stage in a chat's voice chats (the server's vvChatJoinType).
public enum StageAccess: Int, Sendable, Hashable, CaseIterable {
    /// Anyone in the chat.
    case open = 1
    /// Listeners ask, a host or co-host says yes.
    case approval = 2
    /// Only people a host invites.
    case inviteOnly = 3
}

/// Someone in a chat's live session.
public struct LiveMember: Sendable, Hashable, Identifiable, Decodable {
    public var profile: UserProfile
    public var role: LiveRole
    /// Their media id. The server sends it modulo 2,000,000,000 in member lists, so it's always
    /// kept that way here (see `LiveMember.channelUid(fromIdentity:)`).
    public var channelUid: Int

    public var uid: String { profile.uid }
    public var id: String { uid }

    public init(profile: UserProfile, role: LiveRole, channelUid: Int) {
        self.profile = profile
        self.role = role
        self.channelUid = channelUid % Self.channelUidModulus
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let profile = c.value("userProfile", UserProfile.self)
            ?? c.object("userProfile")?.nonEmptyString("uid").map({ UserProfile(uid: $0, nickname: "") }) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "live member without a user"))
        }
        let role = c.int("joinRole") ?? 0
        self.init(profile: profile, role: role == 1 ? .speaker : role == 0 ? .none : .listener, channelUid: c.int("channelUid") ?? 0)
    }

    static let channelUidModulus = 2_000_000_000

    /// The member-list form of a media identity ("1234567890" → its channelUid), or nil when the
    /// identity isn't a number.
    public static func channelUid(fromIdentity identity: String) -> Int? {
        UInt64(identity).map { Int($0 % UInt64(channelUidModulus)) }
    }

    /// The channelUid the server derives from a user id (CRC-32 of the uid), for matching a media
    /// identity to a person before the member list arrives.
    public static func channelUid(forUid uid: String) -> Int {
        Int(CRC32.checksum(Data(uid.utf8)) % UInt32(channelUidModulus))
    }
}

/// What the media server needs to join a chat's live session.
public struct LiveCredentials: Sendable, Equatable {
    /// A LiveKit access token.
    public var token: String
    public var room: String
    public var channelUid: Int
    public var expires: Date
}

/// Live-session changes pushed over the websocket. They only arrive for chats you entered
/// (`RealtimeConnection.enterThread`) or whose live you are in.
public enum LiveEvent: Sendable {
    /// Everyone in the live session (t 102).
    case members(threadId: String, [LiveMember])
    /// Someone joined or changed role (t 106).
    case memberJoined(threadId: String, LiveMember)
    /// Someone left (t 107).
    case memberLeft(threadId: String, uid: String)
    /// A live session started or ended (t 111). `.none` means it ended.
    case kindChanged(threadId: String, LiveKind)
    /// The server closed the session for everyone (t 115).
    case ended(threadId: String, reason: Int)
    /// A host moved you off the stage (t 128).
    case movedToListeners(threadId: String)
    /// A host said yes to your request to speak (t 130).
    case speakApproved(threadId: String)
    /// Who's waiting to speak (t 131).
    case speakRequests(threadId: String, [UserProfile])
    /// A screening room's playlist changed (t 119). The one who changed it isn't told.
    case playlist(threadId: String, ScreeningPlaylist)

    public var threadId: String {
        switch self {
        case .members(let id, _), .memberJoined(let id, _), .memberLeft(let id, _), .kindChanged(let id, _),
             .ended(let id, _), .movedToListeners(let id), .speakApproved(let id), .speakRequests(let id, _),
             .playlist(let id, _):
            id
        }
    }

    /// Parses the live-session frames; nil for anything else.
    static func parse(type: Int, data: Data) -> LiveEvent? {
        guard let frame = try? JSONDecoder().decode(Frame.self, from: data), let o = frame.o, let threadId = o.threadId else { return nil }
        switch type {
        case 102: return .members(threadId: threadId, o.userList?.items ?? [])
        case 106: return o.user.map { .memberJoined(threadId: threadId, $0) }
        case 107: return o.user.map { .memberLeft(threadId: threadId, uid: $0.uid) }
        case 111:
            let kind = LiveKind(rawValue: o.channelType ?? 0) ?? .voice
            return .kindChanged(threadId: threadId, o.status == 0 ? .none : kind)
        case 115: return .ended(threadId: threadId, reason: o.reason ?? 0)
        case 128: return .movedToListeners(threadId: threadId)
        case 130: return .speakApproved(threadId: threadId)
        case 131: return .speakRequests(threadId: threadId, o.userProfileList?.items ?? [])
        case 119: return o.playlist.map { .playlist(threadId: threadId, ScreeningPlaylist(json: $0)) }
        default: return nil
        }
    }

    private struct Frame: Decodable {
        let o: Payload?
        struct Payload: Decodable {
            let threadId: String?
            let userList: LossyArray<LiveMember>?
            let user: LiveMember?
            let channelType: Int?
            let status: Int?
            let reason: Int?
            let userProfileList: LossyArray<UserProfile>?
            let playlist: JSONValue?

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: AnyKey.self)
                threadId = c.nonEmptyString("threadId")
                userList = c.value("userList")
                user = c.value("user")
                channelType = c.int("channelType")
                status = c.int("status")
                reason = c.int("reason")
                userProfileList = c.value("userProfileList")
                playlist = c.value("playlist")
            }
        }
    }
}

/// CRC-32 (IEEE), as zlib computes it.
enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        return crc ^ 0xFFFF_FFFF
    }
}
