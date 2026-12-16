import Foundation
import LiveKit

/// The media half of a live session: one LiveKit room. LiveKit calls its delegate on its own
/// queues; everything is handed to the main actor as an `Event`.
@MainActor
final class LiveMedia {
    enum Event: Sendable {
        case reconnecting
        case reconnected
        /// The room closed without being asked to. `final`: the server removed us or closed it.
        case dropped(final: Bool, message: String?)
        /// How loud each person talking is (0...1), by media identity.
        case speaking([String: Float])
        /// Whose mic is on, by media identity.
        case mics([String: Bool])
        /// The server changed whether we may send audio.
        case canPublish(Bool)
        /// Someone's audio arrived (their volume should be applied).
        case audioArrived(identity: String)
    }

    /// AltAmino's media server (the ios-xp tweak's default; rtc.altamino.top doesn't answer).
    static let serverURL = "wss://rtc.kioraa.xyz"

    var onEvent: (@MainActor (Event) -> Void)?
    private var room: Room?
    private var observer: Observer?
    /// Volumes asked for, by identity, and the ones already set on a track.
    private var volumes: [String: Double] = [:]
    private var applied: [String: Double] = [:]

    var isConnected: Bool { room?.connectionState == .connected }
    var canPublish: Bool { room?.localParticipant.permissions.canPublish ?? false }
    var localIdentity: String? { room?.localParticipant.identity?.stringValue }
    var remoteIdentities: [String] { room?.remoteParticipants.values.compactMap { $0.identity?.stringValue } ?? [] }
    /// Your mic's level right now (0...1).
    var localLevel: Float { room?.localParticipant.audioLevel ?? 0 }

    /// How loud your mic is sent (0...1).
    var micVolume: Float {
        get { AudioManager.shared.mixer.micVolume }
        set { AudioManager.shared.mixer.micVolume = newValue }
    }

    func connect(token: String) async throws {
        await disconnect()
        let observer = Observer()
        let room = Room(delegate: observer, roomOptions: RoomOptions(
            defaultAudioCaptureOptions: AudioCaptureOptions(echoCancellation: true, autoGainControl: true,
                                                            noiseSuppression: true, highpassFilter: true),
            adaptiveStream: true,
            dynacast: true
        ))
        observer.forward = { [weak self, weak observer] event in
            Task { @MainActor in
                guard let self, let observer, self.observer === observer else { return }
                self.onEvent?(event)
            }
        }
        self.room = room
        self.observer = observer
        applied.removeAll()
        try await room.connect(url: Self.serverURL, token: token, connectOptions: ConnectOptions(autoSubscribe: true))
        guard self.room === room else {
            await room.disconnect()
            throw CancellationError()
        }
        onEvent?(.mics(Observer.mics(in: room)))
    }

    func disconnect() async {
        let old = room
        room = nil
        observer = nil
        await old?.disconnect()
    }

    /// Turns your mic on or off. It stays off while the server doesn't let you send.
    func setMicrophone(_ on: Bool) async throws {
        guard let room, room.connectionState == .connected else { return }
        try await room.localParticipant.setMicrophone(enabled: on && room.localParticipant.permissions.canPublish)
    }

    /// Sets how loud someone plays for you (0 = silent, 1 = as sent, up to 10).
    func setVolume(_ volume: Double, identity: String) {
        volumes[identity] = volume
        apply(identity)
    }

    private func apply(_ identity: String) {
        guard let volume = volumes[identity], applied[identity] != volume,
              let participant = room?.remoteParticipants.values.first(where: { $0.identity?.stringValue == identity }) else { return }
        let tracks = participant.audioTracks.compactMap { $0.track as? RemoteAudioTrack }
        guard !tracks.isEmpty else { return }
        applied[identity] = volume
        // Setting a volume waits for WebRTC's signalling thread; keep it off the main thread.
        Task.detached { for track in tracks { track.volume = volume } }
    }

    /// A new track replaces the old one: its volume must be set again.
    func trackArrived(_ identity: String) {
        applied[identity] = nil
        apply(identity)
    }
}

/// LiveKit's delegate. Turns callbacks into `LiveMedia.Event`s.
private final class Observer: RoomDelegate, @unchecked Sendable {
    /// Set once, right after creation, before the room can call back.
    var forward: (@Sendable (LiveMedia.Event) -> Void)?

    static func mics(in room: Room) -> [String: Bool] {
        var mics: [String: Bool] = [:]
        for participant in room.remoteParticipants.values {
            guard let identity = participant.identity?.stringValue else { continue }
            mics[identity] = participant.isMicrophoneEnabled()
        }
        if let identity = room.localParticipant.identity?.stringValue {
            mics[identity] = room.localParticipant.isMicrophoneEnabled()
        }
        return mics
    }

    func room(_ room: Room, didStartReconnectWithMode reconnectMode: ReconnectMode) {
        forward?(.reconnecting)
    }

    func room(_ room: Room, didCompleteReconnectWithMode reconnectMode: ReconnectMode) {
        forward?(.reconnected)
    }

    func room(_ room: Room, didDisconnectWithError error: LiveKitError?) {
        let final: Set<LiveKitErrorType> = [.duplicateIdentity, .participantRemoved, .roomDeleted]
        forward?(.dropped(final: error.map { final.contains($0.type) } ?? false, message: error?.message))
    }

    func room(_ room: Room, didUpdateSpeakingParticipants participants: [Participant]) {
        var levels: [String: Float] = [:]
        for participant in participants {
            if let identity = participant.identity?.stringValue { levels[identity] = participant.audioLevel }
        }
        forward?(.speaking(levels))
    }

    func room(_ room: Room, participantDidConnect participant: RemoteParticipant) {
        forward?(.mics(Self.mics(in: room)))
    }

    func room(_ room: Room, participantDidDisconnect participant: RemoteParticipant) {
        forward?(.mics(Self.mics(in: room)))
    }

    func room(_ room: Room, participant: RemoteParticipant, didSubscribeTrack publication: RemoteTrackPublication) {
        if let identity = participant.identity?.stringValue { forward?(.audioArrived(identity: identity)) }
        forward?(.mics(Self.mics(in: room)))
    }

    func room(_ room: Room, participant: RemoteParticipant, didUnpublishTrack publication: RemoteTrackPublication) {
        forward?(.mics(Self.mics(in: room)))
    }

    func room(_ room: Room, participant: LocalParticipant, didPublishTrack publication: LocalTrackPublication) {
        forward?(.mics(Self.mics(in: room)))
    }

    func room(_ room: Room, participant: LocalParticipant, didUnpublishTrack publication: LocalTrackPublication) {
        forward?(.mics(Self.mics(in: room)))
    }

    func room(_ room: Room, participant: Participant, trackPublication: TrackPublication, didUpdateIsMuted isMuted: Bool) {
        forward?(.mics(Self.mics(in: room)))
    }

    func room(_ room: Room, participant: Participant, didUpdatePermissions permissions: ParticipantPermissions) {
        guard participant is LocalParticipant else { return }
        forward?(.canPublish(permissions.canPublish))
    }
}
