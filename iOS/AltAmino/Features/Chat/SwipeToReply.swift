import SwiftUI
import UIKit

extension View {
    /// Swipe a message to the right to reply, like Messages: the bubble follows the finger, a
    /// reply arrow grows in behind it, a tap of haptics when it's far enough, and it springs back.
    func swipeToReply(enabled: Bool, onReply: @escaping () -> Void) -> some View {
        modifier(SwipeToReply(enabled: enabled, onReply: onReply))
    }
}

private struct SwipeToReply: ViewModifier {
    let enabled: Bool
    let onReply: () -> Void

    @State private var offset: CGFloat = 0
    @State private var armed = false
    private let threshold: CGFloat = 64

    private var progress: CGFloat { min(1, offset / threshold) }

    func body(content: Content) -> some View {
        if #available(iOS 18, *), enabled {
            content
                .offset(x: offset)
                .background(alignment: .leading) {
                    Image(systemName: "arrowshape.turn.up.left.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(armed ? .black : .white)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(armed ? Theme.accent : Color.white.opacity(0.18)))
                        .scaleEffect(armed ? 1 : 0.5 + 0.4 * progress)
                        .opacity(Double(progress))
                        .padding(.leading, 14)
                        .animation(.snappy(duration: 0.2), value: armed)
                        .accessibilityHidden(true)
                }
                .gesture(HorizontalPan(onChange: changed, onEnd: ended))
                .sensoryFeedback(.impact(weight: .medium), trigger: armed) { _, now in now }
                .accessibilityAction(named: "Reply", onReply)
        } else {
            content
        }
    }

    private func changed(_ translation: CGFloat) {
        let pull = max(0, translation)
        // Follows the finger up to the threshold, then resists.
        offset = pull <= threshold ? pull : threshold + (pull - threshold) * 0.25
        armed = pull >= threshold
    }

    private func ended(_ translation: CGFloat) {
        if armed { onReply() }
        armed = false
        withAnimation(.spring(response: 0.35, dampingFraction: 0.72)) { offset = 0 }
    }
}

/// A pan that only starts on a mostly sideways swipe to the right, away from the screen edge, so
/// the chat still scrolls and the edge swipe still goes back.
@available(iOS 18, *)
private struct HorizontalPan: UIGestureRecognizerRepresentable {
    var onChange: (CGFloat) -> Void
    var onEnd: (CGFloat) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let x = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .began, .changed: onChange(x)
        case .ended, .cancelled, .failed: onEnd(x)
        default: break
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            let start = pan.location(in: nil)
            return start.x > 28 && velocity.x > 0 && abs(velocity.x) > abs(velocity.y) * 1.6
        }
    }
}
