import AltAminoCore
import AltAminoLive
import SwiftUI

/// Amino's small dark window that follows you around the app while you're in a voice chat whose
/// chat is off screen: who's on stage, tap to go back to the chat, ✕ to leave. Drag it to either
/// side; it snaps to the nearest edge.
struct FloatingLiveWindow: View {
    let call: LiveCall
    let onOpen: () -> Void

    @State private var onLeft = false
    @State private var y: CGFloat = 0.32
    @State private var drag: CGSize = .zero
    @State private var isDragging = false

    static let voiceSize = CGSize(width: 96, height: 128)
    /// A screening room shrinks to a little player instead.
    static let screeningSize = CGSize(width: 192, height: 108)
    private var size: CGSize { call.screening == nil ? Self.voiceSize : Self.screeningSize }

    var body: some View {
        GeometryReader { proxy in
            let bounds = proxy.size
            let size = self.size
            let x = onLeft ? 10 : bounds.width - size.width - 10
            let top = min(max(bounds.height * y, 60), bounds.height - size.height - 90)
            Group {
                if call.screening != nil { miniPlayer } else { window }
            }
                .offset(x: x + drag.width, y: top + drag.height)
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { value in
                            isDragging = true
                            drag = value.translation
                        }
                        .onEnded { value in
                            let endX = x + value.predictedEndTranslation.width + size.width / 2
                            let endY = top + value.translation.height
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                onLeft = endX < bounds.width / 2
                                y = min(max(endY / max(bounds.height, 1), 0), 1)
                                drag = .zero
                            }
                            isDragging = false
                        }
                )
        }
        .transition(.scale(scale: 0.6).combined(with: .opacity))
    }

    /// The screening, still playing, small: tap to go back, ✕ to leave.
    private var miniPlayer: some View {
        ZStack(alignment: .topTrailing) {
            ScreeningPlayerView(status: call.status, call: call, style: .mini)
                .frame(width: Self.screeningSize.width, height: Self.screeningSize.height)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: 1))
                .overlay(alignment: .bottomLeading) {
                    HStack(spacing: 4) {
                        LiveDot()
                        Text("\(call.status.members.count)").font(.system(size: 11, weight: .bold).monospacedDigit())
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .frame(height: 20)
                    .background(.black.opacity(0.5), in: Capsule())
                    .padding(6)
                }
                .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
                .contentShape(Rectangle())
                .onTapGesture { if !isDragging { onOpen() } }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Screening room, \(call.status.members.count) watching")
                .accessibilityHint("Opens the chat")
                .accessibilityAddTraits(.isButton)

            Button { Task { await call.leave() } } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .black))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(.black.opacity(0.55), in: Circle())
                    .padding(5)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Leave the screening room")
        }
        .scaleEffect(isDragging ? 1.04 : 1)
        .animation(.snappy, value: isDragging)
    }

    private var window: some View {
        let seats = Array(call.speakers.prefix(6))
        return ZStack(alignment: .topTrailing) {
            VStack(spacing: 6) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 6), count: 2), spacing: 8) {
                    ForEach(seats) { member in
                        LiveSeat(member: member, call: call, size: 26, label: .none)
                    }
                }
                .frame(maxHeight: .infinity)
                HStack(spacing: 4) {
                    if call.phase == .reconnecting || call.phase == .connecting {
                        LiveWaveBars(color: call.phase == .reconnecting ? .orange : Theme.accent, height: 10, barCount: 3)
                    } else {
                        LiveDot()
                    }
                    if call.role == .speaker {
                        Image(systemName: call.isMicOn ? "mic.fill" : "mic.slash.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(call.isMicOn ? .white : Theme.unreadRed)
                    }
                    Text("\(call.status.members.count)")
                        .font(.system(size: 11, weight: .bold).monospacedDigit())
                }
                .foregroundStyle(.white)
            }
            .padding(.top, 20)
            .padding(.bottom, 8)
            .frame(width: Self.voiceSize.width, height: Self.voiceSize.height)
            .background(Color.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.85), lineWidth: 1))
            .shadow(color: .black.opacity(0.4), radius: 8, y: 3)
            .contentShape(Rectangle())
            .onTapGesture { if !isDragging { onOpen() } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Voice chat, \(call.status.members.count) in it")
            .accessibilityHint("Opens the chat")
            .accessibilityAddTraits(.isButton)

            Button { Task { await call.leave() } } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .black))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Leave the voice chat")
        }
        .scaleEffect(isDragging ? 1.05 : 1)
        .animation(.snappy, value: isDragging)
    }
}
