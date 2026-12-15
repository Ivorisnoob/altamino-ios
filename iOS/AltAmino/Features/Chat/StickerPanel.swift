import AltAminoCore
import SwiftUI

/// The user's sticker packs: a strip of pack icons and a grid of the chosen pack.
struct StickerPanel: View {
    let library: StickerLibrary
    let onPick: (Sticker) -> Void
    @State private var selected: String?

    var body: some View {
        VStack(spacing: 0) {
            Divider().overlay(.white.opacity(0.08))
            switch library.state {
            case .failed(let error):
                ContentUnavailableView("Couldn't load stickers", systemImage: "face.dashed", description: Text(error.message))
            case .loaded where library.collections.isEmpty:
                ContentUnavailableView("No sticker packs", systemImage: "face.smiling",
                                       description: Text("Sticker packs you turn on in AltAmino show up here."))
            case .loaded:
                packs
                grid
            default:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { await library.load() }
    }

    private var current: StickerCollection? {
        library.collections.first { $0.id == selected } ?? library.collections.first
    }

    private var packs: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(library.collections) { pack in
                    Button { selected = pack.id } label: {
                        RemoteImage(url: pack.icon ?? pack.stickers.first?.smallIcon, maxPixel: 90, mode: .fit)
                            .frame(width: 30, height: 30)
                            .padding(5)
                            .background(current?.id == pack.id ? .white.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(pack.name)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .scrollIndicators(.hidden)
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                ForEach(current?.stickers ?? []) { sticker in
                    Button { onPick(sticker) } label: {
                        RemoteImage(url: sticker.smallIcon, maxPixel: 200, mode: .fit)
                            .aspectRatio(1, contentMode: .fit)
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel(sticker.name ?? "Sticker")
                }
            }
            .padding(10)
        }
        .sensoryFeedback(.selection, trigger: selected)
    }
}
