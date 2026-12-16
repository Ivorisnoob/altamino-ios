import SwiftUI

/// Content cut to a height with a fade and a Show more / Show less button, when it is taller
/// than that height (long bios). Short content shows whole, with no button.
struct Collapsible<Content: View>: View {
    var limit: CGFloat
    @ViewBuilder var content: Content

    @State private var height: CGFloat = 0
    @State private var expanded = false

    /// A little slack, so a few lines over the limit don't hide behind a button.
    private var isLong: Bool { height > limit + 40 }
    private var collapsed: Bool { isLong && !expanded }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            content
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                .frame(height: collapsed ? limit : nil, alignment: .top)
                .clipped()
                .mask {
                    LinearGradient(stops: [.init(color: .black, location: collapsed ? 0.7 : 1), .init(color: .black.opacity(collapsed ? 0 : 1), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
            if isLong {
                Button(expanded ? "Show less" : "Show more") {
                    withAnimation(.snappy) { expanded.toggle() }
                }
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.accent)
                .buttonStyle(.plain)
            }
        }
    }
}
