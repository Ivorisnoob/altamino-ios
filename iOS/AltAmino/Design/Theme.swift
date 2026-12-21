import AltAminoCore
import SwiftUI

/// Colours and sizes measured from Amino, in one place.
enum Theme {
    static let background = Color(hex: "#121214")
    static let surface = Color(hex: "#1E1E22")
    static let surfaceRaised = Color(hex: "#2A2A30")
    static let secondaryText = Color.white.opacity(0.55)
    static let tertiaryText = Color.white.opacity(0.35)

    static let accent = Color(hex: "#3DDBB4")       // teal: SEE ALL, switches, Leader tag
    static let purple = Color(hex: "#6440E8")       // "Check in to all"
    static let coinBlue = Color(hex: "#3A8BF5")
    static let unreadRed = Color(hex: "#F03A3A")
    static let ownBubble = Color(hex: "#6294E6")    // default "Chat Bubble Style"
    static let otherBubble = Color(hex: "#F4F4F6")
    static let leaderTag = Color(hex: "#4CD3B3")
    /// The coin colour as one flat colour, for glows and tints.
    static let coin = Color(hex: "#F4B740")
    static let gold = LinearGradient(colors: [Color(hex: "#FFE38A"), Color(hex: "#E9B23C")], startPoint: .top, endPoint: .bottom)
}

extension Color {
    /// "#RRGGBB", for sending a colour to the server.
    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        let byte = { (v: CGFloat) in Int((min(1, max(0, v)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
    }

    /// "#RRGGBB" or "#RRGGBBAA"; anything else is grey.
    init(hex: String) {
        var value = hex.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("#") { value.removeFirst() }
        var int: UInt64 = 0
        Scanner(string: value).scanHexInt64(&int)
        let r, g, b, a: Double
        switch value.count {
        case 6:
            (r, g, b, a) = (Double((int >> 16) & 0xFF), Double((int >> 8) & 0xFF), Double(int & 0xFF), 255)
        case 8:
            (r, g, b, a) = (Double((int >> 24) & 0xFF), Double((int >> 16) & 0xFF), Double((int >> 8) & 0xFF), Double(int & 0xFF))
        default:
            (r, g, b, a) = (128, 128, 128, 255)
        }
        self.init(.sRGB, red: r / 255, green: g / 255, blue: b / 255, opacity: a / 255)
    }
}

extension UserProfile.NameStyle {
    /// The colour or left-to-right gradient for the name text.
    var style: AnyShapeStyle {
        let colors = self.colors.map { Color(hex: $0) }
        if colors.count > 1 {
            return AnyShapeStyle(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
        }
        return AnyShapeStyle(colors.first ?? .white)
    }
}

/// A user's nickname in their AltAmino name colour (white when they have none).
struct NameText: View {
    let user: UserProfile?
    var fallback = ""
    var font: Font = .system(size: 13, weight: .semibold)
    var defaultColor: Color = .white

    var body: some View {
        Text(user?.nickname ?? fallback)
            .font(font)
            .lineLimit(1)
            .foregroundStyle(user?.nameStyle?.style ?? AnyShapeStyle(defaultColor))
    }
}

/// The gold "LV n" badge.
struct LevelBadge: View {
    let level: Int
    var size: CGFloat = 9

    var body: some View {
        Text("LV\(level)")
            .font(.system(size: size, weight: .heavy, design: .rounded))
            .foregroundStyle(Color(hex: "#6B4A0E"))
            .padding(.horizontal, size * 0.55)
            .padding(.vertical, size * 0.2)
            .background(Theme.gold, in: Capsule())
            .overlay(Capsule().strokeBorder(Color(hex: "#FFF4C9").opacity(0.8), lineWidth: 0.75))
    }
}

/// "Leader", "Curator", "Host" and friends.
struct RoleTag: View {
    enum Kind {
        case leader, curator, agent, host, coHost

        var label: String {
            switch self {
            case .leader: "Leader"
            case .curator: "Curator"
            case .agent: "Agent"
            case .host: "Host"
            case .coHost: "Co-host"
            }
        }
    }

    let kind: Kind

    var body: some View {
        let filled = kind == .leader || kind == .curator || kind == .agent
        Text(kind.label)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(filled ? .white : .black)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(filled ? Theme.leaderTag : .white, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
    }
}

/// A round avatar with a hairline ring, like Amino's.
struct Avatar: View {
    let url: URL?
    var size: CGFloat = 36
    /// The store frame drawn around it. Measured from the official app: with a frame the photo
    /// shrinks to 0.85 of the slot and the frame is 1.25 of it, centred, overlapping a little.
    var frame: UserProfile.AvatarFrame? = nil

    init(url: URL?, size: CGFloat = 36, frame: UserProfile.AvatarFrame? = nil) {
        self.url = url
        self.size = size
        self.frame = frame
    }

    /// A user's avatar with their frame.
    init(user: UserProfile?, size: CGFloat = 36) {
        self.init(url: user?.icon, size: size, frame: user?.avatarFrame)
    }

    static let framedPhotoScale: CGFloat = 0.85
    static let frameScale: CGFloat = 1.25

    var body: some View {
        let loaded = AvatarFrames.shared.frame(frame)
        let photo = loaded == nil ? size : size * Self.framedPhotoScale
        RemoteImage(url: url, maxPixel: size * 3)
            .frame(width: photo, height: photo)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder((loaded?.borderColor ?? .white).opacity(0.85), lineWidth: size > 40 ? 2 : 1))
            .background(Circle().fill(Theme.surfaceRaised))
            .frame(width: size, height: size)
            .overlay {
                if let loaded {
                    UIImageDisplay(image: loaded.image)
                        .frame(width: size * Self.frameScale, height: size * Self.frameScale)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .task(id: frame?.frameId) { await AvatarFrames.shared.load(frame) }
    }
}

/// Soft shadow so white text reads on any photo.
extension View {
    func readableOnImages() -> some View {
        shadow(color: .black.opacity(0.45), radius: 3, x: 0, y: 1)
    }
}
