import AVKit
import AltAminoCore
import AltAminoLive
import SwiftUI

/// A YouTube message: the video's thumbnail with a play badge. Opens YouTube.
struct YouTubeCard: View {
    let videoId: String
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            if let url = URL(string: "https://www.youtube.com/watch?v=\(videoId)") { openURL(url) }
        } label: {
            RemoteImage(url: URL(string: "https://img.youtube.com/vi/\(videoId)/hqdefault.jpg"), maxPixel: 700)
                .frame(width: 240, height: 135)
                .overlay {
                    Image(systemName: "play.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 54, height: 38)
                        .background(Color(hex: "#FF0033"), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .overlay(alignment: .bottomLeading) {
                    Label("YouTube", systemImage: "play.rectangle.fill")
                        .font(.system(size: 11, weight: .bold))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(.black.opacity(0.55), in: Capsule())
                        .foregroundStyle(.white)
                        .padding(8)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// A video message. Plays full screen.
struct VideoCard: View {
    let url: URL
    @State private var isPlaying = false

    var body: some View {
        Button { isPlaying = true } label: {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.black.opacity(0.55))
                .frame(width: 220, height: 150)
                .overlay {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 46))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.black, .white)
                }
        }
        .buttonStyle(.plain)
        .fullScreenCover(isPresented: $isPlaying) {
            FullScreenVideo(url: url)
        }
    }
}

private struct FullScreenVideo: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let player { VideoPlayer(player: player).ignoresSafeArea() }
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .bold))
                    .frame(width: 36, height: 36)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .padding()
        }
        .onAppear {
            // In a voice chat the call owns the audio session; play through it as it is.
            if !LiveAudio.isActive { try? AVAudioSession.sharedInstance().setCategory(.playback) }
            VoicePlayer.shared.stop()
            let player = AVPlayer(url: url)
            self.player = player
            player.play()
        }
        .onDisappear { player?.pause() }
    }
}

/// A photo opened full screen: pinch or double-tap to zoom, drag down to close, share.
struct ImageViewer: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var dragDown: CGFloat = 0

    var body: some View {
        ZStack {
            Color.black.opacity(1 - min(0.7, abs(dragDown) / 400)).ignoresSafeArea()
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .offset(x: offset.width, y: offset.height + dragDown)
                    .gesture(zoom.simultaneously(with: pan))
                    .onTapGesture(count: 2) {
                        withAnimation(.snappy) {
                            if scale > 1 { scale = 1; lastScale = 1; offset = .zero; lastOffset = .zero } else { scale = 2.5; lastScale = 2.5 }
                        }
                    }
            } else {
                ProgressView().tint(.white)
            }
        }
        .overlay(alignment: .top) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .bold))
                        .frame(width: 38, height: 38)
                        .background(.ultraThinMaterial, in: Circle())
                }
                Spacer()
                if let image {
                    ShareLink(item: Image(uiImage: image), preview: SharePreview("Photo", image: Image(uiImage: image))) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 16, weight: .bold))
                            .frame(width: 38, height: 38)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .opacity(dragDown == 0 ? 1 : 0)
        }
        .statusBarHidden()
        .task { image = await ImagePipeline.shared.load(url, maxPixel: 2400) }
    }

    private var zoom: some Gesture {
        MagnifyGesture()
            .onChanged { value in scale = max(1, min(5, lastScale * value.magnification)) }
            .onEnded { _ in
                lastScale = scale
                if scale <= 1 { withAnimation(.snappy) { offset = .zero; lastOffset = .zero } }
            }
    }

    private var pan: some Gesture {
        DragGesture()
            .onChanged { value in
                if scale > 1 {
                    offset = CGSize(width: lastOffset.width + value.translation.width, height: lastOffset.height + value.translation.height)
                } else {
                    dragDown = value.translation.height
                }
            }
            .onEnded { value in
                if scale > 1 {
                    lastOffset = offset
                } else if abs(value.translation.height) > 120 || abs(value.predictedEndTranslation.height) > 300 {
                    dismiss()
                } else {
                    withAnimation(.snappy) { dragDown = 0 }
                }
            }
    }
}
