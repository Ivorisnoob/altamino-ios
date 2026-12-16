import AltAminoCore
import AltAminoLive
import SwiftUI

/// Bouncing sound bars: the voice chat's "working on it" mark, used wherever it connects (the
/// status pill, the bar's buttons, the floating window). Each bar moves at its own pace so it
/// reads as sound rather than a spinner. Still bars with Reduce Motion.
struct LiveWaveBars: View {
    var color: Color = .white
    var height: CGFloat = 14
    var barCount = 4
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: height * 0.16) {
                ForEach(0..<barCount, id: \.self) { i in
                    let speed = 5.2 + Double(i % 3) * 1.4
                    let wave = 0.5 + 0.5 * sin(t * speed + Double(i) * 1.1)
                    let level = reduceMotion ? 0.6 : 0.28 + 0.72 * wave
                    Capsule()
                        .fill(color)
                        .frame(width: max(2, height * 0.2), height: height * level)
                }
            }
            .frame(height: height)
        }
        .accessibilityHidden(true)
    }
}

/// Hangs under the voice chat stage while you're getting in: sound bars and "Connecting", orange
/// "Reconnecting" if the audio drops, then a short "You're listening" (or "on stage") with a
/// check before it tucks away.
struct LiveConnectionPill: View {
    @Environment(LiveCenter.self) private var live
    let threadId: String

    private enum Shown: Equatable {
        case connecting(slow: Bool)
        case reconnecting
        case connected(onStage: Bool)
    }

    @State private var slow = false
    @State private var connected: Bool?  // set briefly after getting in: on stage or not
    @State private var successTick = 0

    private var call: LiveCall? {
        guard let call = live.call, call.threadId == threadId, !call.isEnded else { return nil }
        return call
    }

    private var shown: Shown? {
        switch call?.phase {
        case .connecting: .connecting(slow: slow)
        case .reconnecting: .reconnecting
        default: connected.map { .connected(onStage: $0) }
        }
    }

    var body: some View {
        ZStack {
            if let shown {
                pill(shown)
                    .transition(.asymmetric(
                        insertion: .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.85, anchor: .top)),
                        removal: .opacity.combined(with: .scale(scale: 0.9, anchor: .top))
                    ))
            }
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.78), value: shown)
        .padding(.top, 8)
        .allowsHitTesting(false)
        .sensoryFeedback(.success, trigger: successTick)
        .onChange(of: call?.phase) { old, new in
            guard new == .live, old == .connecting || old == .reconnecting else { return }
            connected = call?.role == .speaker
            successTick += 1
        }
        // "Still connecting" after a few seconds, so a slow join doesn't look stuck.
        .task(id: call?.phase == .connecting) {
            slow = false
            guard call?.phase == .connecting else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { slow = true }
        }
        .task(id: connected) {
            guard connected != nil else { return }
            try? await Task.sleep(for: .seconds(1.8))
            if !Task.isCancelled { connected = nil }
        }
    }

    private func pill(_ shown: Shown) -> some View {
        let (text, tint): (String, Color) = switch shown {
        case .connecting(let slow): (slow ? "Still connecting…" : "Connecting to the voice chat…", Theme.accent)
        case .reconnecting: ("Reconnecting…", .orange)
        case .connected(let onStage): (onStage ? "You're on stage" : "You're listening", Theme.accent)
        }
        return HStack(spacing: 8) {
            if case .connected = shown {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(tint)
                    .transition(.scale.combined(with: .opacity))
            } else {
                LiveWaveBars(color: tint, height: 13)
                    .transition(.scale.combined(with: .opacity))
            }
            Text(text)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .contentTransition(.opacity)
        }
        .padding(.horizontal, 14)
        .frame(height: 32)
        .background {
            Capsule().fill(.ultraThinMaterial)
            Capsule().fill(Color(white: 0.06, opacity: 0.72))
        }
        .overlay(Capsule().strokeBorder(tint.opacity(0.45), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.updatesFrequently)
    }
}
