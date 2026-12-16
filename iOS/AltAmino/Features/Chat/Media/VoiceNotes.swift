import AltAminoLive
import AVFoundation
import Observation
import SwiftUI

/// Plays one voice note at a time across the app.
@MainActor
@Observable
final class VoicePlayer {
    static let shared = VoicePlayer()

    private(set) var currentURL: URL?
    private(set) var isPlaying = false
    private(set) var progress: Double = 0
    private(set) var elapsed: Double = 0

    @ObservationIgnored private var player: AVPlayer?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?

    func toggle(_ url: URL, duration: Double?) {
        if currentURL == url, let player {
            if isPlaying { player.pause(); isPlaying = false } else { player.play(); isPlaying = true }
            return
        }
        stop()
        // In a voice chat the call owns the audio session; play through it as it is.
        if !LiveAudio.isActive {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try? AVAudioSession.sharedInstance().setActive(true)
        }
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        self.player = player
        currentURL = url
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 20), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                let total = item.duration.seconds.isFinite ? item.duration.seconds : (duration ?? 0)
                self.elapsed = time.seconds
                self.progress = total > 0 ? min(1, time.seconds / total) : 0
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
        player.play()
        isPlaying = true
    }

    func stop() {
        player?.pause()
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        timeObserver = nil
        endObserver = nil
        player = nil
        currentURL = nil
        isPlaying = false
        progress = 0
        elapsed = 0
    }
}

/// Records a voice note to an M4A file.
@MainActor
@Observable
final class VoiceRecorder {
    /// `busy`: a voice chat has the microphone.
    enum State: Equatable { case idle, recording, denied, busy }

    private(set) var state: State = .idle
    private(set) var elapsed: TimeInterval = 0
    /// Recent input levels, 0…1, for the live waveform.
    private(set) var levels: [CGFloat] = []

    static let maxDuration: TimeInterval = 180
    /// Bluetooth headset mics (allowBluetooth, renamed allowBluetoothHFP in newer SDKs).
    private static let bluetoothHFP = AVAudioSession.CategoryOptions(rawValue: 0x4)

    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var stoppedDuration: Double?
    @ObservationIgnored private var url: URL?

    func start() async {
        guard state != .recording else { return }
        guard !LiveAudio.isActive else { state = .busy; return }
        let granted = await AVAudioApplication.requestRecordPermission()
        guard granted else { state = .denied; return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, Self.bluetoothHFP])
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString).m4a")
            let recorder = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            ])
            recorder.isMeteringEnabled = true
            guard recorder.record() else { return }
            VoicePlayer.shared.stop()
            self.recorder = recorder
            self.url = url
            elapsed = 0
            levels = []
            state = .recording
            timer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
        } catch {
            state = .idle
        }
    }

    private func tick() {
        guard let recorder else { return }
        recorder.updateMeters()
        elapsed = recorder.currentTime
        let power = recorder.averagePower(forChannel: 0) // -160…0 dB
        let level = CGFloat(max(0, min(1, (power + 50) / 50)))
        levels.append(level)
        if levels.count > 60 { levels.removeFirst(levels.count - 60) }
        if elapsed >= Self.maxDuration {
            // Stop at the limit but keep the note, so it can still be sent.
            stoppedDuration = elapsed
            recorder.stop()
            timer?.invalidate()
            timer = nil
        }
    }

    /// Stops and returns the recording (nil if it was too short to keep).
    func finish() -> (Data, Double)? {
        guard let recorder, let url else { cancel(); return nil }
        let duration = stoppedDuration ?? recorder.currentTime
        recorder.stop()
        cleanUp()
        defer { try? FileManager.default.removeItem(at: url) }
        guard duration >= 0.6, let data = try? Data(contentsOf: url) else { return nil }
        return (data, duration)
    }

    func cancel() {
        recorder?.stop()
        recorder?.deleteRecording()
        cleanUp()
    }

    private func cleanUp() {
        timer?.invalidate()
        timer = nil
        recorder = nil
        url = nil
        stoppedDuration = nil
        state = state == .denied ? .denied : .idle
        if !LiveAudio.isActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}

/// A voice note bubble: play/pause, a progress track and the length.
struct VoiceNoteBubble: View {
    let url: URL?
    let duration: Double?
    let isMine: Bool
    private var player: VoicePlayer { .shared }

    var body: some View {
        let isCurrent = url != nil && player.currentURL == url
        let foreground: Color = isMine ? .white : .black
        HStack(spacing: 10) {
            Image(systemName: isCurrent && player.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 15, weight: .bold))
                .frame(width: 34, height: 34)
                .background(foreground.opacity(0.15), in: Circle())
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 5) {
                WaveformBars(seed: url?.lastPathComponent ?? "", progress: isCurrent ? player.progress : 0, color: foreground)
                    .frame(width: 130, height: 22)
                Text(Self.format(isCurrent && player.elapsed > 0 ? player.elapsed : (duration ?? 0)))
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .opacity(0.7)
            }
        }
        .foregroundStyle(foreground)
        .contentShape(Rectangle())
        .onTapGesture { if let url { player.toggle(url, duration: duration) } }
        .accessibilityLabel("Voice note, \(Self.format(duration ?? 0))")
        .accessibilityAddTraits(.isButton)
    }

    static func format(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// A stable, made-up waveform (the server doesn't send one), filled up to `progress`.
struct WaveformBars: View {
    let seed: String
    let progress: Double
    let color: Color

    var body: some View {
        Canvas { context, size in
            let count = 28
            let gap: CGFloat = 2
            let width = (size.width - gap * CGFloat(count - 1)) / CGFloat(count)
            var hash = UInt64(5381)
            for byte in seed.utf8 { hash = (hash &* 33) &+ UInt64(byte) }
            for i in 0..<count {
                hash = hash &* 6364136223846793005 &+ 1442695040888963407
                let level = 0.25 + CGFloat((hash >> 33) % 1000) / 1000 * 0.75
                let height = max(3, size.height * level)
                let rect = CGRect(x: CGFloat(i) * (width + gap), y: (size.height - height) / 2, width: width, height: height)
                let played = Double(i) / Double(count) < progress
                context.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: .color(color.opacity(played ? 1 : 0.35)))
            }
        }
    }
}

/// Live input level while recording.
struct LiveLevels: View {
    let levels: [CGFloat]

    var body: some View {
        Canvas { context, size in
            let count = 40
            let gap: CGFloat = 2
            let width = (size.width - gap * CGFloat(count - 1)) / CGFloat(count)
            let recent = Array(levels.suffix(count))
            let offset = count - recent.count
            for (i, level) in recent.enumerated() {
                let height = max(3, size.height * level)
                let rect = CGRect(x: CGFloat(i + offset) * (width + gap), y: (size.height - height) / 2, width: width, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: .color(.white))
            }
        }
    }
}
