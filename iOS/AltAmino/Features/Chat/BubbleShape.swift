import SwiftUI

/// Amino's bubble: a rounded rectangle with a small tail near the top, pointing at the avatar.
struct BubbleShape: Shape {
    var tail: Bool
    var tailOnRight: Bool
    var radius: CGFloat = 18
    static let tailWidth: CGFloat = 6

    func path(in rect: CGRect) -> Path {
        var body = rect
        if tail {
            if tailOnRight { body.size.width -= Self.tailWidth } else { body.origin.x += Self.tailWidth; body.size.width -= Self.tailWidth }
        } else {
            if tailOnRight { body.size.width -= Self.tailWidth } else { body.origin.x += Self.tailWidth; body.size.width -= Self.tailWidth }
        }
        let r = min(radius, body.height / 2)
        var path = Path(roundedRect: body, cornerRadius: r, style: .continuous)
        guard tail else { return path }
        let y: CGFloat = min(14, body.height / 2)
        if tailOnRight {
            path.move(to: CGPoint(x: body.maxX - 1, y: y - 5))
            path.addQuadCurve(to: CGPoint(x: rect.maxX, y: y - 6), control: CGPoint(x: body.maxX + 2, y: y - 4))
            path.addQuadCurve(to: CGPoint(x: body.maxX - 1, y: y + 6), control: CGPoint(x: body.maxX + 1, y: y + 2))
            path.closeSubpath()
        } else {
            path.move(to: CGPoint(x: body.minX + 1, y: y - 5))
            path.addQuadCurve(to: CGPoint(x: rect.minX, y: y - 6), control: CGPoint(x: body.minX - 2, y: y - 4))
            path.addQuadCurve(to: CGPoint(x: body.minX + 1, y: y + 6), control: CGPoint(x: body.minX - 1, y: y + 2))
            path.closeSubpath()
        }
        return path
    }
}
