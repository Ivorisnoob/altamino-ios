import AltAminoCore
import SwiftUI

/// An emoji sticker in a chat. Amino draws its own emoji pictures; this uses the system's emoji,
/// drawn large, so they match the keyboard and stay sharp at any size.
struct EmojiStickerView: View {
    let emoji: String
    var size: CGFloat = 120

    var body: some View {
        Text(emoji)
            .font(.system(size: size * 0.8))
            .frame(width: size, height: size)
            .accessibilityLabel("Sticker \(emoji)")
    }
}

/// The emoji offered as free stickers, grouped like the keyboard. Only single-character emoji
/// with emoji presentation: they fit the server's short sticker ids and look the same everywhere.
enum EmojiCatalog {
    struct Group: Identifiable {
        let name: String
        let emoji: [String]
        var id: String { name }
    }

    static let groups: [Group] = [
        Group(name: "Smileys", emoji: scalars(0x1F600...0x1F64F, 0x1F910...0x1F92F, 0x1F970...0x1F97F, 0x1F9D0...0x1F9DF, 0x1FAE0...0x1FAEF)),
        Group(name: "People", emoji: scalars(0x1F440...0x1F492, 0x1F4A0...0x1F4AA, 0x1F930...0x1F94F, 0x1FAF0...0x1FAFF)),
        Group(name: "Animals & Nature", emoji: scalars(0x1F330...0x1F343, 0x1F400...0x1F43F, 0x1F980...0x1F9AF, 0x1FAB0...0x1FABF)),
        Group(name: "Food", emoji: scalars(0x1F344...0x1F37F, 0x1F950...0x1F96F, 0x1F9C0...0x1F9CF, 0x1FAD0...0x1FADF)),
        Group(name: "Activities & Things", emoji: scalars(0x1F380...0x1F3FF, 0x1F4AB...0x1F5FF, 0x1F9E0...0x1F9FF, 0x1FA70...0x1FAAF)),
        Group(name: "Travel", emoji: scalars(0x1F680...0x1F6FF, 0x1F300...0x1F32F)),
        Group(name: "Hearts & Symbols", emoji: scalars(0x1F493...0x1F49F, 0x2600...0x27BF, 0x1F7E0...0x1F7EB)),
    ]

    private static func scalars(_ ranges: ClosedRange<UInt32>...) -> [String] {
        var seen = Set<String>()
        return ranges.flatMap { $0 }.compactMap { value -> String? in
            guard let scalar = Unicode.Scalar(value), scalar.properties.isEmojiPresentation else { return nil }
            let emoji = String(scalar)
            return seen.insert(emoji).inserted ? emoji : nil
        }
    }
}

/// The Emoji tab of the sticker panel.
struct EmojiStickerGrid: View {
    let onPick: (Sticker) -> Void

    var body: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4,
                      pinnedViews: [.sectionHeaders]) {
                ForEach(EmojiCatalog.groups) { group in
                    Section {
                        ForEach(group.emoji, id: \.self) { emoji in
                            Button { onPick(Sticker(emoji: emoji)) } label: {
                                Text(emoji).font(.system(size: 32)).frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(PressableStyle())
                        }
                    } header: {
                        Text(group.name)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Theme.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 4)
                            .background(.ultraThinMaterial)
                    }
                }
            }
            .padding(.horizontal, 8)
        }
    }
}
