import AltAminoCore
import SwiftUI

/// One store item in a grid: its picture, NEW, owned or in-use marks, name and price.
struct StoreTile: View {
    let item: StoreItem
    var isWorn = false
    var isSelected = false

    var body: some View {
        VStack(spacing: 6) {
            StoreItemArt(item: item)
                .aspectRatio(1, contentMode: .fit)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(isSelected ? Theme.accent : .clear, lineWidth: 2.5)
                }
                .overlay(alignment: .topLeading) {
                    if item.isNew && !item.isOwned { StoreBadge(text: "NEW", color: Theme.leaderTag).padding(6) }
                }
                .overlay(alignment: .topTrailing) {
                    if isWorn {
                        StoreBadge(text: "IN USE", color: Theme.accent).padding(6)
                    } else if item.isOwned {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(.white, Theme.accent)
                            .padding(6)
                    }
                }

            Text(item.name)
                .font(.system(size: 14, weight: .medium))
                .lineLimit(1)
                .foregroundStyle(.white)
            StorePriceLabel(item: item)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The picture for an item: a bubble skin drawn for real when it has loaded, else the cover.
struct StoreItemArt: View {
    let item: StoreItem

    var body: some View {
        if item.kind == .chatBubble, let bubble = item.bubble, let skin = BubbleSkins.shared.skin(bubble.bubbleId) {
            ChatBubbleShell(skin: skin, isMine: false) {
                Text("Hi!").font(.system(size: 13, weight: .semibold)).foregroundStyle(skin.textColor)
            }
            .scaleEffect(0.8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            RemoteImage(url: item.icon, maxPixel: 360, mode: .fit)
                .padding(item.kind == .avatarFrame ? 4 : 10)
                .task(id: item.objectId) {
                    if let bubble = item.bubble { await BubbleSkins.shared.load(bubble) }
                }
        }
    }
}

struct StorePriceLabel: View {
    let item: StoreItem

    var body: some View {
        HStack(spacing: 4) {
            if item.isOwned {
                Text("Owned").foregroundStyle(Theme.accent)
            } else {
                switch item.price {
                case .free: Text("Free").foregroundStyle(Theme.accent)
                case .aminoPlus: Text("Amino+").foregroundStyle(Color(hex: "#F5C443"))
                case .coins(let amount):
                    CoinIcon(size: 15)
                    Text(amount.formatted()).foregroundStyle(Color(hex: "#F5B93C"))
                }
            }
        }
        .font(.system(size: 14, weight: .heavy, design: .rounded))
    }
}

struct StoreBadge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .heavy))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Capsule().fill(color))
    }
}
