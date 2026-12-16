import AltAminoCore
import SwiftUI

/// Which pack a sticker message came from; opened from its long-press menu.
struct StickerPackRoute: Identifiable {
    let collectionId: String
    var id: String { collectionId }
}

/// A sticker pack: its stickers, who made it, and getting it into your panel (free, for coins,
/// or switched back on when you already own it).
struct StickerPackSheet: View {
    let collectionId: String
    let library: StickerLibrary

    @Environment(AminoSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var pack: StickerCollection?
    @State private var failed: String?
    @State private var isAdding = false
    @State private var addError: String?
    @State private var confirmBuy = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 4)

    var body: some View {
        NavigationStack {
            Group {
                if let pack {
                    content(pack)
                } else if let failed {
                    ContentUnavailableView("Can't Show This Pack", systemImage: "face.dashed", description: Text(failed))
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Theme.background)
            .navigationTitle("Sticker Pack")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        .task { await load() }
        .alert("Couldn't add the pack", isPresented: Binding(get: { addError != nil }, set: { if !$0 { addError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(addError ?? "") }
    }

    private func content(_ pack: StickerCollection) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack(spacing: 14) {
                    RemoteImage(url: pack.icon ?? pack.stickers.first?.icon, maxPixel: 200, mode: .fit)
                        .frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(pack.name.isEmpty ? "Stickers" : pack.name)
                            .font(.system(size: 19, weight: .heavy))
                            .lineLimit(2)
                        Text([pack.authorName.map { "by \($0)" }, "\(pack.stickersCount) stickers"].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.secondaryText)
                    }
                    Spacer(minLength: 0)
                }
                action(pack)
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(pack.stickers) { sticker in
                        if let icon = sticker.smallIcon ?? sticker.icon {
                            AnimatedImage(url: icon)
                                .aspectRatio(1, contentMode: .fit)
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    @ViewBuilder private func action(_ pack: StickerCollection) -> some View {
        let inPanel = pack.isOwned && pack.isActivated
        Button {
            if case .coins = pack.price, !pack.isOwned { confirmBuy = true } else { Task { await add(pack) } }
        } label: {
            HStack(spacing: 6) {
                if isAdding { ProgressView().tint(.black) }
                else if inPanel { Image(systemName: "checkmark") }
                else if case .coins = pack.price, !pack.isOwned { CoinIcon(size: 16) }
                Text(label(pack, inPanel: inPanel))
            }
            .font(.system(size: 16, weight: .bold))
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .foregroundStyle(inPanel ? .white : .black)
            .background(inPanel ? AnyShapeStyle(.white.opacity(0.12)) : AnyShapeStyle(Theme.accent), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(inPanel || isAdding || (pack.price == .aminoPlus && !pack.isOwned))
        .confirmationDialog("Get this pack?", isPresented: $confirmBuy, titleVisibility: .visible) {
            Button("Buy for \(coinPrice(pack)) coins") { Task { await add(pack) } }
        } message: {
            Text("You have \(session.coins.map { $0.formatted() } ?? "–") coins.")
        }
    }

    private func label(_ pack: StickerCollection, inPanel: Bool) -> String {
        if inPanel { return "In Your Stickers" }
        if pack.isOwned { return "Add to Your Stickers" }
        switch pack.price {
        case .free: return "Get for Free"
        case .coins(let coins): return "Get for \(coins)"
        case .aminoPlus: return "Amino+ Only"
        }
    }

    private func coinPrice(_ pack: StickerCollection) -> Int {
        if case .coins(let coins) = pack.price { return coins }
        return 0
    }

    private func load() async {
        do {
            pack = try await library.pack(collectionId)
        } catch {
            let wrapped = AminoError.wrap(error)
            failed = wrapped.code == APICode.dataNotExist ? "It's a private pack, or it was deleted." : wrapped.message
        }
    }

    private func add(_ pack: StickerCollection) async {
        isAdding = true
        defer { isAdding = false }
        do {
            self.pack = try await library.add(pack)
        } catch {
            let wrapped = AminoError.wrap(error)
            addError = wrapped.code == APICode.notEnoughCoins ? "You don't have enough coins for this pack." : wrapped.message
        }
    }
}
