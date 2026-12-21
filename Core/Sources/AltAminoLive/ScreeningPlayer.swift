import AVFoundation
import AminoKit
import Foundation
import LiveKit
import MediaToolbox
import Observation
import QuartzCore

/// The presenter's side of a screening room: plays the video here and sends it to the room the way
/// Amino's presenters do. Pictures go out as a screen share, sound is mixed into the audio the room
/// hears (with your voice, when your mic is on).
@MainActor
@Observable
public final class ScreeningPlayer {
    /// Shown on the presenter's own screen (an `AVPlayerLayer` looks better than the sent copy).
    public let player = AVPlayer()
    public private(set) var currentTime: Double = 0
    public private(set) var duration: Double = 0
    public private(set) var isPlaying = false
    /// Waiting for the video to arrive.
    public private(set) var isBuffering = false
    /// The item has a picture (false for songs).
    public private(set) var hasVideo = true
    public var progress: Double { duration > 0 ? min(max(currentTime / duration, 0), 1) : 0 }
    var currentItemExists: Bool { player.currentItem != nil }

    /// The item played to its end.
    var onFinished: (() -> Void)?
    var onFailed: ((String) -> Void)?

    @ObservationIgnored private var pump: FramePump?
    @ObservationIgnored private var output: AVPlayerItemVideoOutput?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    init() {
        player.automaticallyWaitsToMinimizeStalling = true
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time) }
        }
        observations.append(player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] player, _ in
            let status = player.timeControlStatus
            Task { @MainActor in
                self?.isPlaying = status == .playing
                self?.isBuffering = status == .waitingToPlayAtSpecifiedRate
            }
        })
    }

    /// Loads something to play and starts it. Frames go to `capturer` (nil: sound only).
    func load(_ url: URL, capturer: BufferCapturer?) async throws {
        stopFeeds()
        currentTime = 0
        duration = 0
        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        hasVideo = !videoTracks.isEmpty
        if let audio = try await asset.loadTracks(withMediaType: .audio).first, let tap = AudioTap.make() {
            let parameters = AVMutableAudioMixInputParameters(track: audio)
            parameters.audioTapProcessor = tap
            let mix = AVMutableAudioMix()
            mix.inputParameters = [parameters]
            item.audioMix = mix
        }
        if hasVideo, let capturer {
            let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: String](),
            ])
            item.add(output)
            self.output = output
            attach(capturer)
        }
        if let seconds = try? await asset.load(.duration).seconds, seconds.isFinite { duration = seconds }
        endObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onFinished?() }
        }
        observations.append(item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            let message = item.error?.localizedDescription ?? "The video couldn't be played."
            Task { @MainActor in self?.onFailed?(message) }
        })
        player.replaceCurrentItem(with: item)
        player.play()
    }

    /// Sends the frames to a (new) screen share, after the media connection was made again.
    func attach(_ capturer: BufferCapturer) {
        pump?.stop()
        guard let output, hasVideo else { return }
        let pump = FramePump(output: output, capturer: capturer)
        pump.start()
        self.pump = pump
    }

    public func play() { player.play() }
    public func pause() { player.pause() }

    public func togglePlay() {
        if player.timeControlStatus == .paused { player.play() } else { player.pause() }
    }

    /// Jumps to a point in the item (0...1).
    public func seek(toFraction fraction: Double) {
        guard duration > 0 else { return }
        seek(to: duration * min(max(fraction, 0), 1))
    }

    /// Jumps by some seconds (negative: back).
    public func skip(by seconds: Double) {
        seek(to: min(max(currentTime + seconds, 0), max(duration - 0.5, 0)))
    }

    private func seek(to seconds: Double) {
        currentTime = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// Stops playing and sending.
    func stop() {
        stopFeeds()
        player.pause()
        player.replaceCurrentItem(with: nil)
        currentTime = 0
        duration = 0
    }

    private func stopFeeds() {
        pump?.stop()
        pump = nil
        output = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        // Keep the player's own observation (the first one).
        if observations.count > 1 {
            observations[1...].forEach { $0.invalidate() }
            observations.removeSubrange(1...)
        }
    }

    private func tick(_ time: CMTime) {
        guard time.isValid, time.seconds.isFinite else { return }
        currentTime = time.seconds
        if duration == 0, let seconds = player.currentItem?.duration.seconds, seconds.isFinite { duration = seconds }
    }

    deinit {
        MainActor.assumeIsolated {
            if let timeObserver { player.removeTimeObserver(timeObserver) }
            pump?.stop()
        }
    }
}

/// Pulls decoded frames from the player and hands them to the screen share, 30 times a second,
/// off the main thread (so it keeps going while the app is in the background with sound playing).
/// While nothing new arrives (paused) it repeats the last frame now and then, so people who join
/// see the picture.
private final class FramePump: @unchecked Sendable {
    private let output: AVPlayerItemVideoOutput
    private let capturer: BufferCapturer
    private let queue = DispatchQueue(label: "screening.frames", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var last: CVPixelBuffer?
    private var lastSent = CACurrentMediaTime()

    init(output: AVPlayerItemVideoOutput, capturer: BufferCapturer) {
        self.output = output
        self.capturer = capturer
    }

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(33), leeway: .milliseconds(4))
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        self.timer = timer
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let time = output.itemTime(forHostTime: now)
        if output.hasNewPixelBuffer(forItemTime: time), let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) {
            last = buffer
            lastSent = now
            capturer.capture(buffer)
        } else if let last, now - lastSent > 0.5 {
            lastSent = now
            capturer.capture(last)
        }
    }
}

/// Copies the sound AVPlayer plays into LiveKit's app-audio input, which is mixed with the mic
/// into what the room hears. The sound keeps playing here as well.
private enum AudioTap {
    /// Kept by the tap between its callbacks.
    final class State: @unchecked Sendable {
        var format: AVAudioFormat?
    }

    static func make() -> MTAudioProcessingTap? {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: nil,
            init: { _, _, storage in
                storage.pointee = Unmanaged.passRetained(State()).toOpaque()
            },
            finalize: { tap in
                Unmanaged<State>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, _, description in
                let state = Unmanaged<State>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                state.format = AVAudioFormat(streamDescription: description)
            },
            unprepare: nil,
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut) == noErr else { return }
                let state = Unmanaged<State>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                let count = AVAudioFrameCount(framesOut.pointee)
                guard count > 0, let format = state.format,
                      let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { return }
                copy.frameLength = count
                let source = UnsafeMutableAudioBufferListPointer(buffers)
                let target = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
                for index in 0..<min(source.count, target.count) {
                    guard let from = source[index].mData, let to = target[index].mData else { continue }
                    let bytes = min(source[index].mDataByteSize, target[index].mDataByteSize)
                    memcpy(to, from, Int(bytes))
                    target[index].mDataByteSize = bytes
                }
                AudioManager.shared.mixer.capture(appAudio: copy)
            }
        )
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap) == noErr else {
            return nil
        }
        return tap
    }
}
