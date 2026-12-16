import SwiftUI
import UIKit

extension View {
    /// Swipe a message like Messages: right to reply, left to edit (your own text). The bubble
    /// follows the finger, the action's icon grows in behind it, a tap of haptics when it's far
    /// enough, and it springs back. A nil action turns that direction off.
    func messageSwipe(onReply: (() -> Void)?, onEdit: (() -> Void)?) -> some View {
        modifier(MessageSwipe(onReply: onReply, onEdit: onEdit))
    }
}

private struct MessageSwipe: ViewModifier {
    let onReply: (() -> Void)?
    let onEdit: (() -> Void)?

    @State private var offset: CGFloat = 0
    @State private var armed = false
    private let threshold: CGFloat = 64

    private var progress: CGFloat { min(1, abs(offset) / threshold) }

    func body(content: Content) -> some View {
        if #available(iOS 18, *), onReply != nil || onEdit != nil {
            content
                .offset(x: offset)
                .background(alignment: .leading) {
                    if onReply != nil { icon("arrowshape.turn.up.left.fill").opacity(offset > 0 ? Double(progress) : 0).padding(.leading, 14) }
                }
                .background(alignment: .trailing) {
                    if onEdit != nil { icon("pencil").opacity(offset < 0 ? Double(progress) : 0).padding(.trailing, 14) }
                }
                .gesture(HorizontalPan(right: onReply != nil, left: onEdit != nil, onChange: changed, onEnd: ended))
                .sensoryFeedback(.impact(weight: .medium), trigger: armed) { _, now in now }
                .modifier(SwipeAccessibility(onReply: onReply, onEdit: onEdit))
        } else {
            content
        }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(armed ? .black : .white)
            .frame(width: 32, height: 32)
            .background(Circle().fill(armed ? Theme.accent : Color.white.opacity(0.18)))
            .scaleEffect(armed ? 1 : 0.5 + 0.4 * progress)
            .animation(.snappy(duration: 0.2), value: armed)
            .accessibilityHidden(true)
    }

    private func changed(_ translation: CGFloat) {
        let allowed = translation > 0 ? (onReply != nil) : (onEdit != nil)
        let pull = allowed ? abs(translation) : 0
        // Follows the finger up to the threshold, then resists.
        let moved = pull <= threshold ? pull : threshold + (pull - threshold) * 0.25
        offset = translation > 0 ? moved : -moved
        armed = pull >= threshold
    }

    private func ended(_ translation: CGFloat) {
        if armed { (offset > 0 ? onReply : onEdit)?() }
        armed = false
        withAnimation(.spring(response: 0.35, dampingFraction: 0.72)) { offset = 0 }
    }
}

private struct SwipeAccessibility: ViewModifier {
    let onReply: (() -> Void)?
    let onEdit: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .accessibilityAction(named: "Reply") { onReply?() }
            .accessibilityAction(named: "Edit") { onEdit?() }
    }
}

/// A pan that only starts on a mostly sideways swipe in an allowed direction, and a rightward one
/// only away from the screen edge, so the chat still scrolls and the edge swipe still goes back.
@available(iOS 18, *)
private struct HorizontalPan: UIGestureRecognizerRepresentable {
    var right: Bool
    var left: Bool
    var onChange: (CGFloat) -> Void
    var onEnd: (CGFloat) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.right = right
        context.coordinator.left = left
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let x = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .began, .changed: onChange(x)
        case .ended, .cancelled, .failed: onEnd(x)
        default: break
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        let coordinator = Coordinator()
        coordinator.right = right
        coordinator.left = left
        return coordinator
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var right = true
        var left = false

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: pan.view)
            guard abs(velocity.x) > abs(velocity.y) * 1.6 else { return false }
            if velocity.x > 0 { return right && pan.location(in: nil).x > 28 }
            return left
        }
    }
}
