import AminoKit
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
        /// Someone started or stopped showing a screen (a screening room's video). Read `screen`.
        case screenChanged
        /// A screening room's presenter said where they are (about twice a second).
        case beat(identity: String, ScreeningBeat)
    }

    /// AltAmino's media server (the ios-xp tweak's default; rtc.altamino.top doesn't answer).
    static let serverURL = "wss://rtc.kioraa.xyz"

    /// LiveKit's own log lines go to the app's debug log, so failures on a phone can be read back.
    private static let logging: Void = LiveKitSDK.setLogger(DebugLogBridge())

    init() {
        _ = Self.logging
    }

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

    /// The screen someone in the room is showing (a screening room's video), and whose it is.
    var screen: (identity: String, track: VideoTrack)? {
        guard let room else { return nil }
        for participant in room.remoteParticipants.values {
            guard let identity = participant.identity?.stringValue else { continue }
            let publications = participant.videoTracks.compactMap { $0 as? RemoteTrackPublication }
            // Amino's presenters publish a screen share named "screen-room"; take any video.
            let best = publications.first { $0.source == .screenShareVideo } ?? publications.first
            if let track = best?.track as? VideoTrack { return (identity, track) }
        }
        return nil
    }

    // MARK: - Presenting a screen (screening rooms)

    private var screenPublication: LocalTrackPublication?

    /// Starts sending a screen as Amino's presenters do: a screen share named "screen-room".
    /// Feed it frames through the returned capturer.
    func publishScreen() async throws -> BufferCapturer {
        guard let room, room.connectionState == .connected else {
            throw AminoError(.network(.notConnectedToInternet), message: "Not connected to the screening room.")
        }
        if let track = screenPublication?.track as? LocalVideoTrack, let capturer = track.capturer as? BufferCapturer {
            return capturer
        }
        let track = await LocalVideoTrack.createBufferTrack(
            name: "screen-room", source: .screenShareVideo,
            options: BufferCaptureOptions(dimensions: .h720_169, fps: 30)
        )
        let options = VideoPublishOptions(
            name: "screen-room",
            screenShareEncoding: VideoEncoding(maxBitrate: 2_000_000, maxFps: 30),
            simulcast: false,
            preferredCodec: .vp8,
            degradationPreference: .maintainResolution
        )
        screenPublication = try await room.localParticipant.publish(videoTrack: track, options: options)
        guard let capturer = track.capturer as? BufferCapturer else {
            throw AminoError(.decoding, message: "Couldn't start the video.")
        }
        return capturer
    }

    func unpublishScreen() async {
        guard let publication = screenPublication else { return }
        screenPublication = nil
        try? await room?.localParticipant.unpublish(publication: publication)
    }

    /// Tells the room where the screening is (presenters, about twice a second).
    func send(_ beat: ScreeningBeat) async {
        guard let room, room.connectionState == .connected else { return }
        try? await room.localParticipant.publish(data: beat.data, options: DataPublishOptions(reliable: false))
    }

    /// Sound the room hears besides your voice (a screening's video), as 0...1.
    func setSharedSoundVolume(_ volume: Float) {
        AudioManager.shared.mixer.appVolume = volume
    }

    /// Sound from the loudspeaker (true) or the earpiece.
    var prefersSpeaker: Bool {
        get {
            #if os(iOS)
            AudioManager.shared.isSpeakerOutputPreferred
            #else
            true
            #endif
        }
        set {
            #if os(iOS)
            AudioManager.shared.isSpeakerOutputPreferred = newValue
            #endif
        }
    }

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
        do {
            try await room.connect(url: Self.serverURL, token: token, connectOptions: ConnectOptions(autoSubscribe: true))
        } catch {
            if self.room === room { self.room = nil; self.observer = nil }
            DebugLog.log("live", "media connect failed: \(error)")
            throw AminoError(.network(.cannotConnectToHost), message: "Couldn't connect to the voice chat's audio. Check your connection and try again.")
        }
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
        screenPublication = nil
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

/// Sends LiveKit's info, warning and error lines to the debug log.
private struct DebugLogBridge: LiveKit.Logger {
    func log(_ message: @autoclosure () -> CustomStringConvertible, _ level: LogLevel, source: @autoclosure () -> String?,
             file: StaticString, type: Any.Type, function: StaticString, line: UInt, metaData: ScopedMetadataContainer) {
        guard level >= .info else { return }
        DebugLog.log("livekit", "\(level) \(type): \(message())")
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
        forward?(.screenChanged)
    }

    func room(_ room: Room, participant: RemoteParticipant, didSubscribeTrack publication: RemoteTrackPublication) {
        if publication.kind == .video {
            forward?(.screenChanged)
            return
        }
        if let identity = participant.identity?.stringValue { forward?(.audioArrived(identity: identity)) }
        forward?(.mics(Self.mics(in: room)))
    }

    func room(_ room: Room, participant: RemoteParticipant, didUnsubscribeTrack publication: RemoteTrackPublication) {
        if publication.kind == .video { forward?(.screenChanged) }
    }

    func room(_ room: Room, participant: RemoteParticipant, didUnpublishTrack publication: RemoteTrackPublication) {
        if publication.kind == .video { forward?(.screenChanged) }
        forward?(.mics(Self.mics(in: room)))
    }

    func room(_ room: Room, participant: RemoteParticipant?, didReceiveData data: Data, forTopic topic: String, encryptionType: EncryptionType) {
        guard let identity = participant?.identity?.stringValue, let beat = ScreeningBeat(data: data) else { return }
        forward?(.beat(identity: identity, beat))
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
