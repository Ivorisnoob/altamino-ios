import SwiftUI

/// AltAmino's profile effects drawn as particles over the profile background.
/// Effects: confetti, snow, sakura, hearts, stars, embers, bubbles, sparkles, aurora, pixels.
struct ProfileEffectView: View {
    let effectId: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            EmptyView()
        } else if effectId == "aurora" {
            AuroraView()
        } else {
            TimelineView(.animation) { timeline in
                Canvas { context, size in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    draw(in: &context, size: size, time: t)
                }
            }
            .allowsHitTesting(false)
        }
    }

    private var style: Style { Style(effectId) }

    private func draw(in context: inout GraphicsContext, size: CGSize, time: Double) {
        let style = style
        for i in 0..<style.count {
            var rng = Seeded(UInt64(i) &* 2654435761 &+ 97)
            let speed = style.speed * (0.6 + rng.next() * 0.8)
            let phase = rng.next()
            let xBase = rng.next()
            let scale = 0.5 + rng.next() * 0.8
            // Progress through the screen, 0…1, looping.
            let p = (time * speed / Double(size.height) + phase).truncatingRemainder(dividingBy: 1)
            let sway = sin(time * (0.8 + rng.next()) + phase * 6.28) * style.sway
            let x = xBase * Double(size.width) + sway
            let y = style.rises ? Double(size.height) * (1 - p) : Double(size.height) * p
            let fade = min(1, min(p, 1 - p) * 6)
            let color = style.colors[i % style.colors.count]
            var c = context
            c.opacity = fade * style.opacity
            c.translateBy(x: x, y: y)
            c.rotate(by: .radians(time * style.spin * (rng.next() - 0.5) * 2 + phase * 6))
            let s = style.size * scale
            switch style.shape {
            case .glyph(let symbol):
                let text = c.resolve(Text(Image(systemName: symbol)).font(.system(size: s)).foregroundStyle(color))
                c.draw(text, at: .zero)
            case .circle:
                c.fill(Path(ellipseIn: CGRect(x: -s / 2, y: -s / 2, width: s, height: s)), with: .color(color))
            case .ring:
                c.stroke(Path(ellipseIn: CGRect(x: -s / 2, y: -s / 2, width: s, height: s)), with: .color(color), lineWidth: 1.2)
            case .rect:
                c.fill(Path(CGRect(x: -s / 2, y: -s / 4, width: s, height: s / 2)), with: .color(color))
            case .square:
                c.fill(Path(CGRect(x: -s / 2, y: -s / 2, width: s, height: s)), with: .color(color))
            case .glow:
                c.addFilter(.blur(radius: s / 3))
                c.fill(Path(ellipseIn: CGRect(x: -s / 2, y: -s / 2, width: s, height: s)), with: .color(color))
            }
        }
    }

    private struct Style {
        enum Shape { case glyph(String), circle, ring, rect, square, glow }
        var shape: Shape = .circle
        var colors: [Color] = [.white]
        var count = 30
        var size: CGFloat = 10
        var speed: Double = 60
        var sway: Double = 20
        var spin: Double = 1
        var rises = false
        var opacity: Double = 0.9

        init(_ id: String) {
            switch id {
            case "confetti":
                shape = .rect; count = 40; size = 10; speed = 90; spin = 4
                colors = [Color(hex: "#FF4D6D"), Color(hex: "#FFD60A"), Color(hex: "#3DDBB4"), Color(hex: "#5B6CFF"), Color(hex: "#F15BB5")]
            case "snow":
                shape = .circle; count = 45; size = 5; speed = 40; sway = 25; spin = 0; colors = [.white]; opacity = 0.85
            case "sakura":
                shape = .glyph("leaf.fill"); count = 24; size = 13; speed = 45; sway = 35; spin = 1.5
                colors = [Color(hex: "#FFB7C5"), Color(hex: "#FF8FAB")]
            case "hearts":
                shape = .glyph("heart.fill"); count = 22; size = 14; speed = 50; rises = true; spin = 0.4
                colors = [Color(hex: "#FF4D6D"), Color(hex: "#FF8FAB")]
            case "stars":
                shape = .glyph("star.fill"); count = 26; size = 11; speed = 35; spin = 0.8
                colors = [Color(hex: "#FFE38A"), .white]
            case "embers":
                shape = .glow; count = 36; size = 6; speed = 55; rises = true; sway = 15; spin = 0
                colors = [Color(hex: "#FF7A00"), Color(hex: "#FFB000"), Color(hex: "#FF4D00")]
            case "bubbles":
                shape = .ring; count = 26; size = 16; speed = 40; rises = true; sway = 18; spin = 0
                colors = [.white.opacity(0.9), Color(hex: "#9BE7FF")]
            case "sparkles":
                shape = .glyph("sparkle"); count = 28; size = 12; speed = 30; spin = 1.2
                colors = [.white, Color(hex: "#FFF4C9"), Color(hex: "#C9B6FF")]
            case "pixels":
                shape = .square; count = 34; size = 6; speed = 60; sway = 0; spin = 0
                colors = [Color(hex: "#00F5D4"), Color(hex: "#F15BB5"), Color(hex: "#FEE440"), Color(hex: "#9B5DE5")]
            default:
                shape = .glyph("sparkle"); count = 20; size = 10; speed = 30
            }
        }
    }

    /// A small deterministic random sequence, so each particle keeps its own path.
    private struct Seeded {
        var state: UInt64
        init(_ seed: UInt64) { state = seed == 0 ? 1 : seed }
        mutating func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 11) / Double(1 << 53)
        }
    }
}

/// Slow, soft bands of colour across the top of the profile.
private struct AuroraView: View {
    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    Ellipse()
                        .fill(LinearGradient(colors: [[Color(hex: "#3DDBB4"), Color(hex: "#5B6CFF")], [Color(hex: "#9B5DE5"), Color(hex: "#00F5D4")], [Color(hex: "#3DA5FF"), Color(hex: "#F15BB5")]][i],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: 420, height: 120)
                        .offset(x: sin(t * 0.3 + Double(i) * 2) * 80, y: CGFloat(i) * 60 - 40 + cos(t * 0.25 + Double(i)) * 20)
                        .rotationEffect(.degrees(sin(t * 0.2 + Double(i)) * 12))
                        .blur(radius: 40)
                        .opacity(0.45)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: 360, alignment: .top)
        }
        .allowsHitTesting(false)
    }
}
