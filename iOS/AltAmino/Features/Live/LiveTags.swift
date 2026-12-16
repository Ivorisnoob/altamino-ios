import AltAminoCore
import SwiftUI

/// Amino's teal "LIVE" tag: before a chat's title in its header and in chat lists.
struct LiveBadge: View {
    var body: some View {
        Text("LIVE")
            .font(.system(size: 11, weight: .black))
            .foregroundStyle(Color(hex: "#0E3B30"))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .accessibilityLabel("Live")
    }
}

/// The "Live" chip over a chat's picture in grids (Discover's Live now, public chatrooms), with
/// the kind of session as its symbol.
struct LiveChip: View {
    let kind: LiveKind

    var body: some View {
        Label("Live", systemImage: kind.symbol)
            .labelStyle(TightLabelStyle())
            .font(.system(size: 11, weight: .heavy))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .frame(height: 20)
            .background(Color(hex: "#1FAE8C"), in: Capsule())
            .accessibilityLabel(kind.spokenName)
    }
}

extension LiveKind {
    var symbol: String {
        switch self {
        case .video: "video.fill"
        case .screening: "play.rectangle.fill"
        case .avatar: "person.wave.2.fill"
        default: "waveform"
        }
    }

    var spokenName: String {
        switch self {
        case .video: "Live video chat"
        case .screening: "Live screening room"
        case .avatar: "Live avatar chat"
        default: "Live voice chat"
        }
    }
}
