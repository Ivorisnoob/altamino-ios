import AltAminoCore
import AltAminoLive
import AminoKit
import SwiftUI

/// A screening room's screen with player controls, inline in the chat or full screen.
///
/// What it shows, in order: the presenter's own player (on their phone), the room's live picture,
/// or a poster (the video's thumbnail, a song's cover art, "getting it ready", or "nothing
/// playing yet"). A thin progress line always runs along the bottom; tapping shows the rest of
/// the controls, which hide again after a few seconds while something plays. Only the presenter
/// gets play, pause, skip and seek; everyone else sees where it is.
struct ScreeningPlayerView: View {
    enum Style { case inline, fullScreen, mini }

    /// The chat's live session as the app knows it.
    let status: LiveBoard.Status
    /// You, in this chat's screening (nil while you aren't in it yet).
    let call: LiveCall?
    var style: Style = .inline
    /// Registers its picture for Picture in Picture (only the view the user is looking at should).
    var usesPictureInPicture = true
    var onExpand: () -> Void = {}
    var onPlaylist: () -> Void = {}
    var onClose: () -> Void = {}

    @Environment(ScreeningPictureInPicture.self) private var pictureInPicture
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var controlsShown = true
    @State private var hideTask: Task<Void, Never>?
    @State private var scrubbing: Double?
    @State private var pictureShowing = false

    private var screening: ScreeningRoom? { call?.screening }
    private var playlist: ScreeningPlaylist { screening?.playlist ?? status.playlist ?? ScreeningPlaylist() }
    private var item: ScreeningItem? { playlist.current }
    private var isPresenter: Bool { screening?.isPresenting == true }
    private var progress: Double { scrubbing ?? screening?.progress ?? 0 }
    private var isPlaying: Bool {
        if let player = screening?.player { return player.isPlaying || player.isBuffering }
        return playlist.status == .playing || playlist.status == .loading
    }

    var body: some View {
        ZStack {
            Color.black
            poster
            picture
            if style != .mini {
                controls
                    .opacity(controlsShown || !isPlaying ? 1 : 0)
                    .animation(.easeInOut(duration: 0.22), value: controlsShown)
            }
            progressLine
                .opacity(style == .mini || !(controlsShown || !isPlaying) ? 1 : 0)
        }
        .contentShape(Rectangle())
        .onTapGesture { if style != .mini { toggleControls() } }
        .onChange(of: isPlaying, initial: true) { _, playing in if playing { scheduleHide() } }
        .accessibilityElement(children: .contain)
    }

    // MARK: - Picture

    @ViewBuilder private var picture: some View {
        let pip = usesPictureInPicture ? pictureInPicture : nil
        if let player = screening?.player, player.hasVideo, item != nil {
            ScreeningPlayerSurface(player: player, pictureInPicture: pip)
                .transition(.opacity)
        } else if let feed = screening?.screen, screening?.isAudioOnly != true {
            ScreeningScreen(feed: feed, pictureInPicture: pip, isShowing: $pictureShowing)
                .opacity(pictureShowing ? 1 : 0)
                .animation(.easeOut(duration: 0.3), value: pictureShowing)
        }
    }

    /// Under the picture: shows until the first frame arrives, and for songs.
    @ViewBuilder private var poster: some View {
        GeometryReader { proxy in
            let small = proxy.size.height < 140
            ZStack {
                if let thumbnail = item?.thumbnailURL {
                    RemoteImage(url: thumbnail, maxPixel: 480)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .blur(radius: 26)
                        .opacity(0.55)
                        .clipped()
                } else {
                    LinearGradient(colors: [Color(hex: "#1B2B4A"), Color(hex: "#3A1E4F")], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                posterContent(small: small)
                    .padding(small ? 8 : 18)
            }
        }
    }

    @ViewBuilder private func posterContent(small: Bool) -> some View {
        if let preparing = screening?.preparing {
            VStack(spacing: 10) {
                ProgressView().tint(.white).controlSize(small ? .small : .regular)
                if !small {
                    Text("Getting it ready")
                        .font(.system(size: 15, weight: .bold))
                    Text(preparing).font(.system(size: 13)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    Text("The first play of a YouTube video takes a moment.")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
            }
            .foregroundStyle(.white)
        } else if let item, screening?.isAudioOnly == true || item.isAudioOnly {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LinearGradient(colors: [Theme.accent, Theme.purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: "music.note").font(.system(size: small ? 18 : 30, weight: .bold)).foregroundStyle(.white)
                }
                .frame(width: small ? 40 : 72, height: small ? 40 : 72)
                if !small {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.title).font(.system(size: 15, weight: .bold)).lineLimit(2)
                        if isPlaying { LiveWaveBars(color: Theme.accent, height: 14, barCount: 5) }
                    }
                    .foregroundStyle(.white)
                }
            }
        } else if let thumbnail = item?.thumbnailURL, !pictureShowing || screening?.screen == nil {
            RemoteImage(url: thumbnail, maxPixel: 700, mode: .fit)
                .overlay {
                    if call == nil || playlist.status == .loading {
                        ProgressView().tint(.white)
                    }
                }
        } else if item == nil {
            VStack(spacing: small ? 4 : 8) {
                Image(systemName: "popcorn.fill")
                    .font(.system(size: small ? 20 : 32))
                    .foregroundStyle(Theme.accent)
                    .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)
                if !small {
                    Text(isPresenter ? "Pick something to watch" : "Nothing's playing yet")
                        .font(.system(size: 15, weight: .bold))
                    if isPresenter {
                        Button(action: onPlaylist) {
                            Label("Add a Video", systemImage: "plus")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(Color(hex: "#0E3B30"))
                                .padding(.horizontal, 14)
                                .frame(height: 34)
                                .background(Theme.accent, in: Capsule())
                        }
                        .buttonStyle(PressableStyle())
                        .padding(.top, 2)
                    } else {
                        Text(call == nil ? "Join to watch with everyone." : "The host will start a video soon.")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
            .foregroundStyle(.white)
        }
    }

    // MARK: - Controls

    private var controls: some View {
        ZStack {
            // Darkens the edges so white controls read on any picture.
            LinearGradient(stops: [.init(color: .black.opacity(0.55), location: 0), .init(color: .clear, location: 0.3),
                                   .init(color: .clear, location: 0.6), .init(color: .black.opacity(0.7), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                if isPresenter, item != nil { transport }
                Spacer(minLength: 0)
                bottomBar
            }
            .padding(style == .fullScreen ? 18 : 10)
        }
        .foregroundStyle(.white)
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            if style == .fullScreen {
                circleButton("chevron.down", label: "Close full screen", action: onClose)
            }
            HStack(spacing: 5) {
                LiveDot()
                Text("LIVE").font(.system(size: 11, weight: .black))
                Text("·").opacity(0.6)
                Image(systemName: "eye.fill").font(.system(size: 10, weight: .bold))
                Text("\(status.members.count)").font(.system(size: 12, weight: .bold).monospacedDigit())
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(.black.opacity(0.45), in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Live, \(status.members.count) watching")
            if playlist.status == .paused && !isPresenter {
                Label("Paused", systemImage: "pause.fill")
                    .font(.system(size: 11, weight: .bold))
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .background(.black.opacity(0.45), in: Capsule())
            }
            Spacer(minLength: 0)
            if ScreeningPictureInPicture.isSupported, usesPictureInPicture, pictureInPicture.isPossible {
                circleButton(pictureInPicture.isActive ? "pip.exit" : "pip.enter", label: "Picture in Picture") {
                    pictureInPicture.toggle()
                }
            }
            circleButton("list.bullet", label: "Playlist", action: onPlaylist)
            if style == .inline {
                circleButton("arrow.up.left.and.arrow.down.right", label: "Full screen", action: onExpand)
            }
        }
    }

    private var transport: some View {
        HStack(spacing: style == .fullScreen ? 44 : 30) {
            transportButton("gobackward.10", size: 22, label: "Back 10 seconds") { screening?.skip(by: -10) }
            transportButton(isPlaying ? "pause.fill" : "play.fill", size: 30, label: isPlaying ? "Pause" : "Play") {
                screening?.togglePlay()
            }
            .contentTransition(.symbolEffect(.replace))
            transportButton("goforward.10", size: 22, label: "Forward 10 seconds") { screening?.skip(by: 10) }
            if screening?.hasNext == true {
                transportButton("forward.end.fill", size: 20, label: "Next") {
                    Task { await screening?.playNext() }
                }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: isPlaying)
    }

    private var bottomBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let item {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title)
                            .font(.system(size: style == .fullScreen ? 17 : 14, weight: .bold))
                            .lineLimit(1)
                        if let author = item.author {
                            Text(author).font(.system(size: 12)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    if item.duration > 0 {
                        Text("\(Self.time(progress * item.duration)) / \(Self.time(item.duration))")
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                ScreeningScrubber(progress: progress, isEnabled: isPresenter) { value in
                    scrubbing = value
                    keepControls()
                } onEnd: { value in
                    screening?.seek(toFraction: value)
                    scrubbing = nil
                    scheduleHide()
                }
            }
        }
    }

    /// The always-there line along the bottom while the controls are hidden.
    private var progressLine: some View {
        VStack {
            Spacer()
            GeometryReader { proxy in
                Capsule().fill(Theme.accent)
                    .frame(width: proxy.size.width * progress)
                    .animation(.linear(duration: 0.5), value: progress)
            }
            .frame(height: 2.5)
        }
        .allowsHitTesting(false)
    }

    private func circleButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            keepControls()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .frame(width: 32, height: 32)
                .background(.black.opacity(0.45), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
    }

    private func transportButton(_ symbol: String, size: CGFloat, label: String, action: @escaping () -> Void) -> some View {
        Button {
            action()
            keepControls()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .bold))
                .frame(width: size * 1.9, height: size * 1.9)
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
    }

    // MARK: - Showing and hiding the controls

    private func toggleControls() {
        controlsShown.toggle()
        if controlsShown { scheduleHide() }
    }

    private func keepControls() {
        controlsShown = true
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled, isPlaying, scrubbing == nil else { return }
            controlsShown = false
        }
    }

    static func time(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

/// The progress bar: a thin track that thickens under your finger. Presenters drag it to seek.
struct ScreeningScrubber: View {
    let progress: Double
    let isEnabled: Bool
    let onChange: (Double) -> Void
    let onEnd: (Double) -> Void
    @State private var dragging = false

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25))
                Capsule().fill(Theme.accent).frame(width: width * progress)
                if isEnabled {
                    Circle()
                        .fill(.white)
                        .frame(width: dragging ? 16 : 11, height: dragging ? 16 : 11)
                        .shadow(color: .black.opacity(0.3), radius: 2)
                        .offset(x: width * progress - (dragging ? 8 : 5.5))
                }
            }
            .frame(height: dragging ? 6 : 3.5)
            .frame(maxHeight: .infinity)
            .animation(.snappy(duration: 0.18), value: dragging)
            .contentShape(Rectangle())
            .gesture(isEnabled ? DragGesture(minimumDistance: 0)
                .onChanged { value in
                    dragging = true
                    onChange(min(max(value.location.x / width, 0), 1))
                }
                .onEnded { value in
                    dragging = false
                    onEnd(min(max(value.location.x / width, 0), 1))
                } : nil)
        }
        .frame(height: 22)
        .sensoryFeedback(.selection, trigger: dragging)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue("\(Int(progress * 100)) percent")
        .accessibilityAdjustableAction { direction in
            guard isEnabled else { return }
            onEnd(min(max(progress + (direction == .increment ? 0.05 : -0.05), 0), 1))
        }
    }
}
