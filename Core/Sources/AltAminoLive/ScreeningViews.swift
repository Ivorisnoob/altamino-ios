#if os(iOS)
import AVFoundation
import AVKit
import LiveKit
import Observation
import SwiftUI
import UIKit

/// Picture in Picture for the screening room on screen. The video views register here; the UI's
/// button and state read it. Leaving the app while a screening plays starts it by itself.
@MainActor
@Observable
public final class ScreeningPictureInPicture: NSObject, AVPictureInPictureControllerDelegate {
    public private(set) var isActive = false
    public private(set) var isPossible = false
    @ObservationIgnored private var controller: AVPictureInPictureController?
    @ObservationIgnored private var possible: NSKeyValueObservation?

    public static var isSupported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    public override init() {}

    func use(_ controller: AVPictureInPictureController?) {
        guard controller !== self.controller else { return }
        self.controller?.stopPictureInPicture()
        self.controller = controller
        controller?.delegate = self
        controller?.canStartPictureInPictureAutomaticallyFromInline = true
        possible = controller?.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] controller, _ in
            let value = controller.isPictureInPicturePossible
            Task { @MainActor in self?.isPossible = value }
        }
        if controller == nil { isPossible = false }
    }

    public func toggle() {
        guard let controller else { return }
        if controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        } else {
            controller.startPictureInPicture()
        }
    }

    public nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        Task { @MainActor in self.isActive = true }
    }

    public nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        Task { @MainActor in self.isActive = false }
    }
}

/// What a screening room's presenter is showing, live. Fits the picture inside its frame.
public struct ScreeningScreen: UIViewRepresentable {
    let feed: ScreenFeed
    let pictureInPicture: ScreeningPictureInPicture?
    /// The first picture arrived.
    @Binding var isShowing: Bool

    public init(feed: ScreenFeed, pictureInPicture: ScreeningPictureInPicture? = nil, isShowing: Binding<Bool> = .constant(true)) {
        self.feed = feed
        self.pictureInPicture = pictureInPicture
        _isShowing = isShowing
    }

    public func makeUIView(context: Context) -> RemoteScreenView {
        let view = RemoteScreenView()
        view.onShowing = { showing in
            if isShowing != showing { isShowing = showing }
        }
        return view
    }

    public func updateUIView(_ view: RemoteScreenView, context: Context) {
        view.show(feed.track)
        view.pictureInPicture = pictureInPicture
    }

    public static func dismantleUIView(_ view: RemoteScreenView, coordinator: ()) {
        view.show(nil)
    }
}

/// Holds LiveKit's video view, drawing through a sample-buffer layer so Picture in Picture can
/// take it over.
public final class RemoteScreenView: UIView, AVPictureInPictureSampleBufferPlaybackDelegate {
    private let video = VideoView()
    private let watcher = RenderWatcher()
    private var pip: AVPictureInPictureController?
    var onShowing: ((Bool) -> Void)?
    weak var pictureInPicture: ScreeningPictureInPicture? {
        didSet { if pictureInPicture !== oldValue { attachPictureInPicture() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        video.layoutMode = .fit
        video.renderMode = .sampleBuffer
        video.delegates.add(delegate: watcher)
        watcher.onChange = { [weak self] isRendering in
            Task { @MainActor in
                self?.onShowing?(isRendering)
                self?.attachPictureInPicture()
            }
        }
        video.frame = bounds
        video.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(video)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(_ track: VideoTrack?) {
        guard video.track !== track else { return }
        video.track = track
        if track == nil { onShowing?(false) }
        DispatchQueue.main.async { [weak self] in self?.attachPictureInPicture() }
    }

    private func attachPictureInPicture() {
        guard let pictureInPicture, ScreeningPictureInPicture.isSupported else { return }
        if pip == nil, let layer = video.avSampleBufferDisplayLayer {
            pip = AVPictureInPictureController(contentSource: .init(sampleBufferDisplayLayer: layer, playbackDelegate: self))
        }
        pictureInPicture.use(pip)
    }

    // A live picture: no timeline, never paused, nothing to skip.
    public nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController, setPlaying playing: Bool) {}

    public nonisolated func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    public nonisolated func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController) -> Bool { false }

    public nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}

    public nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController, skipByInterval skipInterval: CMTime) async {}
}

/// Hears when LiveKit's view starts or stops drawing.
private final class RenderWatcher: NSObject, VideoViewDelegate, @unchecked Sendable {
    var onChange: (@Sendable (Bool) -> Void)?

    func videoView(_ videoView: VideoView, didUpdate isRendering: Bool) {
        onChange?(isRendering)
    }
}

/// The presenter's own view of what they show: the player itself, sharper than the sent copy.
public struct ScreeningPlayerSurface: UIViewRepresentable {
    let player: ScreeningPlayer
    let pictureInPicture: ScreeningPictureInPicture?

    public init(player: ScreeningPlayer, pictureInPicture: ScreeningPictureInPicture? = nil) {
        self.player = player
        self.pictureInPicture = pictureInPicture
    }

    public func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.playerLayer.player = player.player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    public func updateUIView(_ view: PlayerLayerView, context: Context) {
        if view.playerLayer.player !== player.player { view.playerLayer.player = player.player }
        if let pictureInPicture, ScreeningPictureInPicture.isSupported {
            if view.pip == nil { view.pip = AVPictureInPictureController(playerLayer: view.playerLayer) }
            pictureInPicture.use(view.pip)
        }
    }
}

public final class PlayerLayerView: UIView {
    public override static var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    var pip: AVPictureInPictureController?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}
#endif
