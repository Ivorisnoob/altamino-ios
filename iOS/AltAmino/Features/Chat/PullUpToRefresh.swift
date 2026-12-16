import SwiftUI

extension View {
    /// Pulling a scroll view up past its end shows a spinner and runs `action` when you let go,
    /// like Amino's chat (which checks for new messages that way).
    func pullUpToRefresh(_ action: @escaping () async -> Void) -> some View {
        modifier(PullUpToRefresh(action: action))
    }
}

private struct PullUpToRefresh: ViewModifier {
    let action: () async -> Void

    @State private var pull: CGFloat = 0
    @State private var isRefreshing = false
    @State private var didRefresh = 0
    private let threshold: CGFloat = 44

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    // How far the content's end has been pulled above the visible bottom edge (the
                    // edge above the composer). Measured on UIKit: at rest this is exactly 0.
                    let visibleBottom = geometry.visibleRect.maxY - geometry.contentInsets.bottom
                    return max(0, visibleBottom - max(geometry.contentSize.height, geometry.containerSize.height))
                } action: { _, value in
                    pull = value
                }
                .onScrollPhaseChange { old, new in
                    // Let go while pulled far enough.
                    guard old == .interacting, new != .interacting, pull >= threshold, !isRefreshing else { return }
                    isRefreshing = true
                    didRefresh += 1
                    Task {
                        await action()
                        withAnimation(.snappy) { isRefreshing = false }
                    }
                }
                .overlay(alignment: .bottom) {
                    indicator
                        .padding(.bottom, 8)
                        .allowsHitTesting(false)
                }
                .sensoryFeedback(.impact(weight: .light), trigger: pull >= threshold) { _, now in now }
        } else {
            content
        }
    }

    @ViewBuilder private var indicator: some View {
        let progress = min(1, pull / threshold)
        if isRefreshing || progress > 0.05 {
            ZStack {
                if isRefreshing {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 14, weight: .bold))
                        .rotationEffect(.degrees(progress >= 1 ? 180 : 0))
                        .animation(.snappy, value: progress >= 1)
                }
            }
            .frame(width: 34, height: 34)
            .background(.ultraThinMaterial, in: Circle())
            .opacity(isRefreshing ? 1 : Double(progress))
            .scaleEffect(isRefreshing ? 1 : 0.6 + 0.4 * progress)
            .transition(.opacity)
        }
    }
}
