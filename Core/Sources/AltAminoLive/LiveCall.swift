import AltAminoCore
import AminoKit
import Foundation
import Observation

/// You, in one chat's live session: the signalling over the websocket, the media over LiveKit,
/// your role and mic, and your own volume choices for each person.
///
/// Get one from `LiveCenter`, which keeps at most one running.
@MainActor
@Observable
public final class LiveCall {
    public enum Phase: Equatable, Sendable {
        case connecting
        case live
        /// The media connection dropped and is coming back.
        case reconnecting
        case ended(reason: String?)
    }

    public let ndcId: Int
    public let threadId: String
    public private(set) var thread: ChatThread
    public let kind: LiveKind
    public private(set) var phase: Phase = .connecting {
        didSet { if phase == .live && startedAt == nil { startedAt = Date() } }
    }
    /// When you got in, for the timer.
    public private(set) var startedAt: Date?
    public private(set) var role: LiveRole = .none
    /// Your mic is sending.
    public private(set) var isMicOn = false
    /// You asked a host to let you speak and are waiting.
    public private(set) var hasAskedToSpeak = false
    /// How loud each person is right now (0...1), by uid. Only people talking are in it.
    public private(set) var levels: [String: Float] = [:]
    /// People whose mic is on, by uid.
    public private(set) var openMics: Set<String> = []
    /// Tells the user something (a failed action, a host's decision). `LiveCenter` shows it.
    var onNotice: ((String) -> Void)?
    /// The chat is on screen; the floating window hides then.
    public var isChatOnScreen = false
    /// How loud each person plays for you (0...2, 1 = as sent), by uid.
    public private(set) var volumes: [String: Double]
    /// People you silenced for yourself in this session.
    public private(set) var mutedForMe: Set<String> = []
    /// Sound from the loudspeaker (on by default) or the earpiece.
    public var prefersSpeaker = true {
        didSet { media.prefersSpeaker = prefersSpeaker }
    }
    /// How loud your mic is sent (0...1).
    public var micVolume: Double {
        didSet {
            micVolume = min(max(micVolume, 0), 1)
            LivePreferences.micVolume = micVolume
            applyMicVolume()
        }
    }

    public var isEnded: Bool { if case .ended = phase { true } else { false } }
    public var status: LiveBoard.Status { session.lives.status(threadId: threadId) }
    public var speakers: [LiveMember] { status.speakers }
    public var listeners: [LiveMember] { status.listeners }
    public var speakRequests: [UserProfile] { status.speakRequests }
    public var myUid: String? { session.uid }
    /// Hosts and co-hosts (and both people in a private chat) run the session.
    public var isOrganizer: Bool { thread.isOrganizer(session.uid) }
    /// Only the chat's members can go on stage; anyone else who can open the chat (a public chat
    /// they haven't joined) can still listen.
    public var canTakeStage: Bool { thread.isMember }
    /// Listeners can go on stage without asking.
    public var canSpeakFreely: Bool { canTakeStage && (isOrganizer || !thread.speakersNeedApproval) }
    /// Your mic's level right now (0...1), for a meter. Read it on a timer while one is shown.
    public var micLevel: Float { media.localLevel }
    /// The screening room, when this session is one.
    public private(set) var screening: ScreeningRoom?

    private func tell(_ message: String) {
        onNotice?(message)
    }

    /// Called once when the session ends, however it ends.
    var onEnded: ((String?) -> Void)?

    @ObservationIgnored private let session: AminoSession
    @ObservationIgnored private let media = LiveMedia()
    @ObservationIgnored private var subscription: EventSubscription?
    @ObservationIgnored private var heartbeat: Task<Void, Never>?
    @ObservationIgnored private var recovery: Task<Void, Never>?
    /// The mic should be on whenever you're allowed to send.
    @ObservationIgnored private var wantsMic = false
    /// A host let you speak; the server checks this when you go on stage.
    @ObservationIgnored private var approved = false

    init(session: AminoSession, thread: ChatThread, kind: LiveKind) {
        self.session = session
        self.thread = thread
        self.kind = kind
        ndcId = thread.ndcId
        threadId = thread.threadId
        volumes = LivePreferences.volumes
        micVolume = LivePreferences.micVolume
        media.onEvent = { [weak self] event in self?.handle(event) }
        if kind == .screening {
            let screening = ScreeningRoom(session: session, media: media, ndcId: ndcId, threadId: threadId) { [weak self] message in
                self?.tell(message)
            }
            screening.isMicOn = { [weak self] in self?.isMicOn ?? false }
            screening.uidForIdentity = { [weak self] identity in self?.uid(forIdentity: identity) }
            self.screening = screening
        }
    }

    // MARK: - Starting and leaving

    /// Starts the session (`start`) or joins the running one. Speakers who join start with the mic
    /// off; whoever starts it starts talking.
    func begin(start: Bool, asListener: Bool = false) async throws {
        let role: LiveRole = start || (canSpeakFreely && !asListener) ? .speaker : .listener
        LiveAudio.isActive = true
        session.lives.joinedThreadId = threadId
        session.keepsConnectionAlive = true
        subscription = session.subscribe { [weak self] event in self?.handle(event) }
        DebugLog.log("live", "\(start ? "start" : "join") x\(ndcId) \(threadId.prefix(8)) as \(role)")
        do {
            await session.realtime.enterThread(ndcId: ndcId, threadId: threadId)
            try stillWanted()
            if start {
                try await session.realtime.setLiveKind(kind, ndcId: ndcId, threadId: threadId)
                session.lives.started(kind, threadId: threadId)
            }
            try await take(role)
            try stillWanted()
            try await connectMedia()
            try stillWanted()
            startHeartbeat()
            phase = .live
            if let screening {
                if start {
                    // The sound of what's shown goes out with your voice, so the mic is
                    // needed even while you're muted.
                    if !(await LiveAudio.requestMicrophone()) {
                        tell("Allow the microphone in Settings so the room can hear what you show.")
                    }
                    await screening.startPresenting()
                    await applyMic()
                } else {
                    screening.screenChanged()
                    Task { await screening.joined() }
                }
            } else if start {
                await setMic(true)
            }
        } catch {
            // Also when left while still connecting (closing the chat while listening starts):
            // undo whatever got through, so the server doesn't keep a seat for us.
            DebugLog.log("live", "couldn't \(start ? "start" : "join"): \(error)")
            await tearDown(signalling: true)
            finish(nil)
            throw error
        }
    }

    /// Throws once the call was left, so a join still under way stops there.
    private func stillWanted() throws {
        if isEnded { throw CancellationError() }
    }

    /// Leaves the session. It keeps going for the others unless you were its last speaker.
    public func leave() async {
        guard !isEnded else { return }
        DebugLog.log("live", "leave \(threadId.prefix(8))")
        await tearDown(signalling: true)
        finish(nil)
    }

    /// Organizers: ends the session for everyone.
    public func endForEveryone() async {
        guard isOrganizer, !isEnded else { return }
        do {
            try await session.realtime.setLiveKind(.none, ndcId: ndcId, threadId: threadId)
        } catch {
            tell(AminoError.wrap(error).message)
            return
        }
        await leave()
    }

    // MARK: - Your role and mic

    /// Turns your mic on or off (speakers only).
    public func setMic(_ on: Bool) async {
        guard role == .speaker else { return }
        if on, !(await LiveAudio.requestMicrophone()) {
            tell("Microphone access is off. Allow it in Settings to talk.")
            return
        }
        wantsMic = on
        await applyMic()
    }

    private func applyMic() async {
        let on = wantsMic && role == .speaker
        // A presenter's mic stays open (silent while muted): the sound of what they show goes
        // out through it.
        let presenting = screening?.isPresenting == true && role == .speaker
        do {
            try await media.setMicrophone(on || presenting)
            if on || presenting { media.prefersSpeaker = prefersSpeaker }
            applyMicVolume()
            isMicOn = on && media.canPublish
        } catch {
            isMicOn = false
            tell("Couldn't turn on the microphone.")
            DebugLog.log("live", "mic \(on) failed: \(error)")
        }
    }

    /// Listeners: goes on stage, or asks a host first when the chat needs that.
    public func goOnStage() async {
        guard role == .listener, !isEnded else { return }
        guard canTakeStage else {
            tell("Join the chat to speak.")
            return
        }
        guard canSpeakFreely || approved else {
            await askToSpeak()
            return
        }
        do {
            try await take(.speaker)
            approved = false
            hasAskedToSpeak = false
            if !media.canPublish {
                // The media token carries your role. The server may update it live; if it
                // hasn't shortly, reconnect with a fresh one.
                try? await Task.sleep(for: .seconds(1.5))
                if !media.canPublish { try await connectMedia() }
            }
            await setMic(true)
        } catch {
            tell(AminoError.wrap(error).message)
        }
    }

    /// Speakers: steps down to the listeners.
    public func leaveStage() async {
        guard role == .speaker, !isEnded else { return }
        wantsMic = false
        await applyMic()
        do { try await take(.listener) } catch { tell(AminoError.wrap(error).message) }
    }

    public func askToSpeak() async {
        guard role == .listener, !hasAskedToSpeak else { return }
        guard canTakeStage else {
            tell("Join the chat to speak.")
            return
        }
        do {
            try await session.realtime.requestToSpeak(ndcId: ndcId, threadId: threadId)
            hasAskedToSpeak = true
        } catch {
            tell(AminoError.wrap(error).message)
        }
    }

    public func withdrawRequest() async {
        guard hasAskedToSpeak else { return }
        try? await session.realtime.declineSpeakRequest(ndcId: ndcId, threadId: threadId)
        hasAskedToSpeak = false
    }

    // MARK: - Organizers


    public func approve(_ uid: String) async {
        do { try await session.realtime.approveSpeakRequest(uid: uid, ndcId: ndcId, threadId: threadId) } catch { tell(AminoError.wrap(error).message) }
    }

    public func decline(_ uid: String) async {
        do { try await session.realtime.declineSpeakRequest(uid: uid, ndcId: ndcId, threadId: threadId) } catch { tell(AminoError.wrap(error).message) }
    }

    public func declineAll() async {
        do { try await session.realtime.clearSpeakRequests(ndcId: ndcId, threadId: threadId) } catch { tell(AminoError.wrap(error).message) }
    }

    public func moveToListeners(_ uid: String) async {
        do {
            try await session.realtime.moveToListeners(uid: uid, ndcId: ndcId, threadId: threadId)
            session.lives.setRole(.listener, uid: uid, threadId: threadId)
        } catch {
            tell(AminoError.wrap(error).message)
        }
    }

    private func applyMicVolume() {
        let presentingMuted = screening?.isPresenting == true && !wantsMic
        media.micVolume = presentingMuted ? 0 : Float(micVolume)
    }

    // MARK: - Your volume choices

    public func volume(for uid: String) -> Double { volumes[uid] ?? 1 }

    public func setVolume(_ volume: Double, for uid: String) {
        let volume = min(max(volume, 0), 2)
        volumes[uid] = volume == 1 ? nil : volume
        LivePreferences.volumes = volumes
        applyVolumes()
    }

    public func isMutedForMe(_ uid: String) -> Bool { mutedForMe.contains(uid) }

    public func setMutedForMe(_ muted: Bool, uid: String) {
        if muted { mutedForMe.insert(uid) } else { mutedForMe.remove(uid) }
        applyVolumes()
    }

    private func applyVolumes() {
        for identity in media.remoteIdentities {
            guard let uid = uid(forIdentity: identity) else { continue }
            media.setVolume(mutedForMe.contains(uid) ? 0 : volume(for: uid), identity: identity)
        }
    }

    // MARK: - Internals

    /// Takes a role in the session on the server.
    private func take(_ role: LiveRole) async throws {
        let me = try await session.realtime.joinLive(as: role, ndcId: ndcId, threadId: threadId)
        self.role = role
        if var me {
            me.role = role
            session.lives.upsert(me, threadId: threadId)
        } else if let uid = session.uid {
            session.lives.setRole(role, uid: uid, threadId: threadId)
        }
    }

    /// Connects the media, trying a few times with fresh credentials: the first connection
    /// sometimes drops while it's being set up.
    private func connectMedia(attempts: Int = 3) async throws {
        var attempt = 1
        while true {
            do {
                let credentials = try await session.realtime.liveCredentials(ndcId: ndcId, threadId: threadId)
                try await media.connect(token: credentials.token)
                break
            } catch {
                guard attempt < attempts, !isEnded, !(error is CancellationError) else { throw error }
                DebugLog.log("live", "media attempt \(attempt) failed, trying again")
                try await Task.sleep(for: .seconds(Double(attempt)))
                attempt += 1
            }
        }
        applyMicVolume()
        media.prefersSpeaker = prefersSpeaker
        DebugLog.log("live", "media connected as \(media.localIdentity ?? "?"), canPublish \(media.canPublish), \(media.remoteIdentities.count) others")
        applyVolumes()
    }

    /// The server forgets members it hasn't heard from in 90 s.
    private func startHeartbeat() {
        heartbeat?.cancel()
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled, let self else { return }
                await self.session.realtime.heartbeat()
            }
        }
    }

    private func tearDown(signalling: Bool) async {
        heartbeat?.cancel()
        recovery?.cancel()
        screening?.stop()
        wantsMic = false
        isMicOn = false
        await media.disconnect()
        if signalling {
            _ = try? await session.realtime.joinLive(as: .none, ndcId: ndcId, threadId: threadId)
            if !isChatOnScreen { await session.realtime.leaveThread(ndcId: ndcId, threadId: threadId) }
        }
        if let uid = session.uid { session.lives.setRole(.none, uid: uid, threadId: threadId) }
    }

    private func finish(_ reason: String?) {
        guard !isEnded else { return }
        phase = .ended(reason: reason)
        role = .none
        levels = [:]
        subscription = nil
        if session.lives.joinedThreadId == threadId { session.lives.joinedThreadId = nil }
        session.keepsConnectionAlive = false
        LiveAudio.isActive = false
        onEnded?(reason)
    }

    /// The server's word on the session, from the websocket.
    private func handle(_ event: CoreEvent) {
        guard !isEnded else { return }
        switch event {
        case .realtime(.live(let live)) where live.threadId == threadId:
            switch live {
            case .kindChanged(_, .none), .ended:
                DebugLog.log("live", "ended by the server")
                Task {
                    await tearDown(signalling: false)
                    finish("The \(kind.name) ended.")
                }
            case .movedToListeners:
                role = .listener
                if let uid = session.uid { session.lives.setRole(.listener, uid: uid, threadId: threadId) }
                wantsMic = false
                Task { await applyMic() }
                tell("A host moved you to the listeners.")
            case .speakApproved:
                approved = true
                hasAskedToSpeak = false
                Task { await goOnStage() }
            default:
                applyVolumes()
            }
        case .threadChanged(let fresh) where fresh.threadId == threadId:
            thread = fresh
        case .reconnected:
            // A new socket: the server may have let our seat go. Take it again.
            Task {
                await session.realtime.enterThread(ndcId: ndcId, threadId: threadId)
                try? await take(role)
            }
        default:
            break
        }
    }

    /// The media side's news.
    private func handle(_ event: LiveMedia.Event) {
        guard !isEnded else { return }
        switch event {
        case .reconnecting:
            if phase == .live { phase = .reconnecting }
        case .reconnected:
            phase = .live
            Task { await applyMic() }
        case .dropped(let final, let message):
            DebugLog.log("live", "media dropped (final \(final)): \(message ?? "-")")
            if final {
                Task {
                    await tearDown(signalling: true)
                    finish("You were removed from the voice chat.")
                }
            } else {
                recover()
            }
        case .speaking(let byIdentity):
            var levels: [String: Float] = [:]
            for (identity, level) in byIdentity {
                if let uid = uid(forIdentity: identity) { levels[uid] = level }
            }
            self.levels = levels
        case .mics(let byIdentity):
            openMics = Set(byIdentity.compactMap { identity, on in on ? uid(forIdentity: identity) : nil })
        case .canPublish(let can):
            DebugLog.log("live", "canPublish \(can)")
            if can { Task { await applyMic() } } else { isMicOn = false }
        case .screenChanged:
            screening?.screenChanged()
        case .beat(let identity, let beat):
            screening?.received(beat, identity: identity)
        case .audioArrived(let identity):
            DebugLog.log("live", "audio from \(identity) (\(uid(forIdentity: identity).map { String($0.prefix(8)) } ?? "unknown"))")
            if let uid = uid(forIdentity: identity) {
                media.setVolume(mutedForMe.contains(uid) ? 0 : volume(for: uid), identity: identity)
            }
            media.trackArrived(identity)
        }
    }

    /// Reconnects the media with fresh credentials after it dropped, a few times, then gives up.
    private func recover() {
        guard recovery == nil else { return }
        phase = .reconnecting
        recovery = Task { [weak self] in
            for attempt in 1...4 {
                try? await Task.sleep(for: .seconds(Double(attempt)))
                guard let self, !Task.isCancelled, !self.isEnded else { return }
                do {
                    try await self.connectMedia(attempts: 1)
                    self.phase = .live
                    await self.applyMic()
                    await self.screening?.mediaReconnected()
                    self.recovery = nil
                    return
                } catch {
                    DebugLog.log("live", "reconnect \(attempt) failed: \(error)")
                }
            }
            guard let self, !self.isEnded else { return }
            self.recovery = nil
            await self.tearDown(signalling: true)
            self.finish("Lost the connection to the voice chat.")
        }
    }

    /// Who a media identity is. Identities are channel uids (a CRC-32 of the user id) or, on
    /// newer servers, the user id itself.
    private func uid(forIdentity identity: String) -> String? {
        if identity == media.localIdentity { return session.uid }
        if UUID(uuidString: identity) != nil { return identity.lowercased() }
        guard let channelUid = LiveMember.channelUid(fromIdentity: identity) else { return nil }
        let members = status.members
        return members.first { $0.channelUid == channelUid }?.uid
            ?? members.first { LiveMember.channelUid(forUid: $0.uid) == channelUid }?.uid
    }
}
