import AltAminoCore
import PhotosUI
import SwiftUI

/// The sticker panel under the message bar: Recent, the free emoji, My Stickers and your packs,
/// with a button for managing them. Hold a sticker to save it to My Stickers or take it out.
struct StickerPanel: View {
    let library: StickerLibrary
    let onPick: (Sticker) -> Void
    var onNotice: (String) -> Void = { _ in }

    @State private var selected: String
    @State private var showsPacks = false
    @State private var adding: [PhotosPickerItem] = []
    @State private var addProgress: (done: Int, total: Int)?

    private static let emojiTab = "emoji"
    private static let recentTab = "recent"

    init(library: StickerLibrary, onPick: @escaping (Sticker) -> Void, onNotice: @escaping (String) -> Void = { _ in }) {
        self.library = library
        self.onPick = onPick
        self.onNotice = onNotice
        // Opens on Recent, like Amino, once there's something in it.
        _selected = State(initialValue: library.recents.isEmpty ? Self.emojiTab : Self.recentTab)
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider().overlay(.white.opacity(0.08))
            tabs
            content
        }
        .task { await library.load() }
        .sheet(isPresented: $showsPacks) { StickerPacksSheet(library: library) }
        .onChange(of: adding) { _, items in
            guard !items.isEmpty else { return }
            adding = []
            Task { await addToMyStickers(items) }
        }
        .sensoryFeedback(.selection, trigger: selected)
    }

    @ViewBuilder private var content: some View {
        switch selected {
        case Self.emojiTab:
            EmojiStickerGrid(onPick: pick)
        case Self.recentTab:
            if library.recents.isEmpty {
                hint("Stickers you send show up here.", systemImage: "clock")
            } else {
                grid(library.recents, in: nil)
            }
        default:
            switch library.state {
            case .failed(let error):
                ContentUnavailableView("Couldn't load stickers", systemImage: "face.dashed", description: Text(error.message))
            case .loaded:
                if let pack = current {
                    grid(pack.stickers, in: pack)
                } else {
                    hint("Sticker packs you turn on show up here.", systemImage: "face.smiling")
                }
            default:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var current: StickerCollection? {
        library.collections.first { $0.id == selected } ?? library.collections.first
    }

    private func isSelected(_ pack: StickerCollection) -> Bool {
        selected != Self.emojiTab && selected != Self.recentTab && current?.id == pack.id
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    if !library.recents.isEmpty {
                        tab(Self.recentTab, label: "Recent") {
                            Image(systemName: "clock.fill").font(.system(size: 20)).foregroundStyle(.white.opacity(0.8))
                        }
                    }
                    tab(Self.emojiTab, label: "Emoji") {
                        Text("😀").font(.system(size: 24))
                    }
                    ForEach(library.collections) { pack in
                        tab(pack.id, label: pack.name, isOn: isSelected(pack)) {
                            if pack.isMyStickers {
                                Image(systemName: "star.fill").font(.system(size: 20)).foregroundStyle(Color(hex: "#FFD25A"))
                            } else {
                                RemoteImage(url: pack.icon ?? pack.stickers.first?.smallIcon, maxPixel: 90, mode: .fit)
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)

            Button { showsPacks = true } label: {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 44, height: 40)
            }
            .buttonStyle(.plain)
            .overlay(alignment: .leading) { Rectangle().fill(.white.opacity(0.08)).frame(width: 1, height: 24) }
            .accessibilityLabel("Your sticker packs")
        }
    }

    private func tab(_ id: String, label: String, isOn: Bool? = nil, @ViewBuilder icon: () -> some View) -> some View {
        let on = isOn ?? (selected == id)
        return Button { selected = id } label: {
            icon()
                .frame(width: 30, height: 30)
                .padding(5)
                .background(on ? .white.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func grid(_ stickers: [Sticker], in pack: StickerCollection?) -> some View {
        let isMine = pack?.isMyStickers == true
        return ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                if isMine {
                    AddStickerTile(selection: $adding, limit: min(20, StickerStudio.maxStickers - stickers.count))
                        .disabled(addProgress != nil)
                }
                ForEach(stickers) { sticker in
                    Button { pick(sticker) } label: { StickerCell(sticker: sticker) }
                        .buttonStyle(PressableStyle())
                        .accessibilityLabel(sticker.name ?? sticker.emoji ?? "Sticker")
                        .contextMenu { menu(for: sticker, inMyStickers: isMine) }
                }
            }
            .padding(10)
            if isMine && stickers.isEmpty {
                Text("Hold a sticker or a photo in a chat to save it here, or add your own pictures with +.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
        }
        .overlay {
            if isMine, let addProgress {
                ProgressCard(text: "Adding \(addProgress.done) of \(addProgress.total)…")
            }
        }
    }

    @ViewBuilder private func menu(for sticker: Sticker, inMyStickers: Bool) -> some View {
        if inMyStickers {
            Button(role: .destructive) {
                Task {
                    do { try await library.removeFromMyStickers([sticker]) } catch { onNotice(StickerError.editing(error)) }
                }
            } label: { Label("Remove from My Stickers", systemImage: "star.slash") }
        } else if library.myStickers != nil, let icon = sticker.icon, !library.isInMyStickers(icon) {
            Button {
                Task {
                    do {
                        try await library.saveToMyStickers(icon, name: sticker.name)
                        onNotice("Added to My Stickers")
                    } catch { onNotice(StickerError.saving(error)) }
                }
            } label: { Label("Add to My Stickers", systemImage: "star") }
        }
    }

    private func pick(_ sticker: Sticker) {
        library.noteUsed(sticker)
        onPick(sticker)
    }

    private func addToMyStickers(_ items: [PhotosPickerItem]) async {
        addProgress = (0, items.count)
        defer { addProgress = nil }
        let pictures = await StickerEncoder.pictures(from: items)
        guard !pictures.isEmpty else { return onNotice("Couldn't read those pictures.") }
        addProgress = (0, pictures.count)
        do {
            try await library.addToMyStickers(pictures.map(\.picture)) { done in addProgress = (done, pictures.count) }
            onNotice(pictures.count == 1 ? "Added to My Stickers" : "Added \(pictures.count) stickers")
        } catch {
            onNotice(StickerError.saving(error))
        }
    }

    private func hint(_ text: String, systemImage: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage).font(.system(size: 26)).foregroundStyle(Theme.tertiaryText)
            Text(text).font(.system(size: 14)).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One sticker in a grid: its picture, or a free emoji drawn large.
struct StickerCell: View {
    let sticker: Sticker

    var body: some View {
        Group {
            if let emoji = sticker.emoji {
                Text(emoji).font(.system(size: 36)).minimumScaleFactor(0.5)
            } else {
                RemoteImage(url: sticker.smallIcon ?? sticker.icon, maxPixel: 200, mode: .fit)
            }
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(1, contentMode: .fit)
    }
}

/// A small dark card with a spinner, over a grid that's busy uploading.
struct ProgressCard: View {
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            ProgressView().tint(.white)
            Text(text).font(.system(size: 14, weight: .bold)).monospacedDigit()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial, in: Capsule())
        .transition(.opacity.combined(with: .scale(scale: 0.9)))
    }
}
