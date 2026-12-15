import AltAminoCore
import SwiftUI

/// The emoji offered first when reacting.
enum QuickReactions {
    static let all = ["❤️", "😂", "😮", "😢", "👍", "🔥"]
}

/// Reaction pills under a message.
struct ReactionPills: View {
    let reactions: [ChatMessage.Reaction]
    let alignTrailing: Bool
    let onTap: (ChatMessage.Reaction) -> Void

    var body: some View {
        FlowLayout(spacing: 4, alignment: alignTrailing ? .trailing : .leading) {
            ForEach(reactions) { reaction in
                Button { onTap(reaction) } label: {
                    HStack(spacing: 3) {
                        if reaction.kind == "sticker", let icon = reaction.icon {
                            RemoteImage(url: icon, maxPixel: 60, mode: .fit).frame(width: 16, height: 16)
                        } else {
                            Text(reaction.value).font(.system(size: 13))
                        }
                        if reaction.count > 1 {
                            Text("\(reaction.count)").font(.system(size: 12, weight: .bold).monospacedDigit())
                        }
                    }
                    .padding(.horizontal, 7)
                    .frame(height: 24)
                    .background(reaction.isMine ? Theme.ownBubble.opacity(0.9) : Color.black.opacity(0.45), in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(reaction.isMine ? 0.5 : 0.15), lineWidth: 1))
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(reaction.kind != "emoji")
            }
        }
        .animation(.snappy, value: reactions)
    }
}
