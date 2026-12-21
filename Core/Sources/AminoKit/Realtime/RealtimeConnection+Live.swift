import Foundation

/// Live sessions (voice chats, and later video and screening rooms) over the websocket.
///
/// The flow, as the official clients do it: enter the chat (t 100), start a session if you're
/// allowed to (t 108), join it as a speaker or listener (t 112), then ask for media credentials
/// (t 200) and connect to the media server with them. While in it, send a heartbeat (t 116) at
/// least every 90 s or the server drops you.
extension RealtimeConnection {
    /// Says this chat is on screen. The server answers with its live session, if one is running,
    /// as `.live` events, and keeps sending its changes until `leaveThread`.
    @discardableResult
    public func enterThread(ndcId: Int, threadId: String) async -> Bool {
        await send(type: 100, payload: ["ndcId": .int(ndcId), "threadId": .string(threadId)])
    }

    /// Says this chat is off screen. This also takes you out of its live session, so don't send it
    /// while you're in one.
    @discardableResult
    public func leaveThread(ndcId: Int, threadId: String) async -> Bool {
        await send(type: 103, payload: ["ndcId": .int(ndcId), "threadId": .string(threadId)])
    }

    /// Starts a live session (hosts, co-hosts and either person in a private chat), or ends it
    /// for everyone with `.none`.
    public func setLiveKind(_ kind: LiveKind, ndcId: Int, threadId: String) async throws {
        _ = try await request(type: 108, payload: [
            "ndcId": .int(ndcId), "threadId": .string(threadId), "channelType": .int(kind.rawValue),
        ])
    }

    /// Joins a running session, changes your role in it, or leaves it with `.none`.
    /// Returns you as a member (with your media id).
    @discardableResult
    public func joinLive(as role: LiveRole, ndcId: Int, threadId: String) async throws -> LiveMember? {
        let reply = try await request(type: 112, payload: [
            "ndcId": .int(ndcId), "threadId": .string(threadId), "joinRole": .int(role.rawValue),
        ])
        return reply.decode(LiveMember.self, at: "user")
    }

    /// Everyone in a chat's live session right now.
    public func liveMembers(ndcId: Int, threadId: String) async throws -> [LiveMember] {
        let reply = try await request(type: 105, payload: ["ndcId": .int(ndcId), "threadId": .string(threadId)])
        return reply.decode(LossyArray<LiveMember>.self, at: "userList")?.items ?? []
    }

    /// Media credentials for the session you're in. They carry your current role, so ask again
    /// after going on stage.
    public func liveCredentials(ndcId: Int, threadId: String) async throws -> LiveCredentials {
        let reply = try await request(type: 200, payload: ["ndcId": .int(ndcId), "threadId": .string(threadId)])
        guard let token = reply["channelKey"]?.string, !token.isEmpty else {
            throw AminoError(.decoding, message: "The server didn't send voice credentials.")
        }
        return LiveCredentials(
            token: token,
            room: reply["channelName"]?.string ?? threadId,
            channelUid: (reply["channelUid"]?.int ?? 0) % LiveMember.channelUidModulus,
            expires: Date().addingTimeInterval(TimeInterval(reply["expiredTime"]?.int ?? 3600))
        )
    }

    /// A screening room's playlist (t 122 → t 119). Fails while the chat has no screening with
    /// someone presenting, or for people who aren't in the chat.
    public func screeningPlaylist(ndcId: Int, threadId: String) async throws -> ScreeningPlaylist {
        let reply = try await request(type: 122, payload: ["ndcId": .int(ndcId), "threadId": .string(threadId)])
        return ScreeningPlaylist(json: reply["playlist"] ?? .object([:]))
    }

    /// Organizers: replaces a screening room's playlist (t 120 → t 121). Everyone else in the
    /// room is sent it (t 119).
    public func setScreeningPlaylist(_ playlist: ScreeningPlaylist, ndcId: Int, threadId: String) async throws {
        _ = try await request(type: 120, payload: ["ndcId": .int(ndcId), "threadId": .string(threadId), "playlist": playlist.json])
    }

    /// Keeps your seat in a live session (the server forgets members silent for 90 s).
    @discardableResult
    public func heartbeat() async -> Bool {
        await send(type: 116, payload: [:])
    }

    /// Asks the hosts to let you speak.
    public func requestToSpeak(ndcId: Int, threadId: String) async throws {
        _ = try await request(type: 138, payload: ["ndcId": .int(ndcId), "threadId": .string(threadId)])
    }

    /// Takes back your request to speak, or (hosts) turns someone else's down.
    public func declineSpeakRequest(uid: String? = nil, ndcId: Int, threadId: String) async throws {
        var payload: [String: JSONValue] = ["ndcId": .int(ndcId), "threadId": .string(threadId)]
        if let uid { payload["uid"] = .string(uid) }
        _ = try await request(type: 136, payload: payload)
    }

    /// Hosts: lets someone onto the stage.
    public func approveSpeakRequest(uid: String, ndcId: Int, threadId: String) async throws {
        _ = try await request(type: 134, payload: ["ndcId": .int(ndcId), "threadId": .string(threadId), "uid": .string(uid)])
    }

    /// Hosts: turns down everyone waiting.
    public func clearSpeakRequests(ndcId: Int, threadId: String) async throws {
        _ = try await request(type: 132, payload: ["ndcId": .int(ndcId), "threadId": .string(threadId)])
    }

    /// Hosts: moves a speaker down to the listeners.
    public func moveToListeners(uid: String, ndcId: Int, threadId: String) async throws {
        _ = try await request(type: 126, payload: ["ndcId": .int(ndcId), "threadId": .string(threadId), "targetUid": .string(uid)])
    }
}

extension JSONValue {
    /// Decodes the value at `key` as a model.
    func decode<T: Decodable>(_ type: T.Type, at key: String) -> T? {
        guard let value = self[key], let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
