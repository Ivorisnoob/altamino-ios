import AltAminoCore
import SwiftUI

/// A whole store section, laid out like the official See All page: the picked item on you at the
/// top (your avatar in the frame, or your message in the bubble) with its price, the grid below.
/// Added: search, filters, sort, wearing and taking off, and a clear purchase sheet.
struct StoreSectionView: View {
    let route: StoreSectionRoute

    @Environment(StoreModel.self) private var store
    @State private var selectedId: String?
    @State private var query = ""
    @State private var filter: Filter = .all
    @State private var sort: Sort = .featured
    @State private var buying: StoreItem?
    @State private var isWorking = false
    @State private var failure: String?

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", owned = "Owned", affordable = "Can afford", free = "Free"
        var id: String { rawValue }
    }

    enum Sort: String, CaseIterable, Identifiable {
        case featured = "Featured", priceLow = "Price: low to high", priceHigh = "Price: high to low", name = "Name"
        var id: String { rawValue }
    }

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)

    private var allItems: [StoreItem] {
        store.catalog[route.groupId] ?? store.sections.first { $0.groupId == route.groupId }?.preview ?? []
    }

    private var items: [StoreItem] {
        var list = allItems
        let text = query.trimmingCharacters(in: .whitespaces)
        if !text.isEmpty { list = list.filter { $0.name.localizedCaseInsensitiveContains(text) } }
        switch filter {
        case .all: break
        case .owned: list = list.filter(\.isOwned)
        case .affordable: list = list.filter { $0.isOwned || $0.coinPrice.map { $0 <= store.coins ?? 0 } ?? ($0.price == .free) }
        case .free: list = list.filter { $0.price == .free }
        }
        switch sort {
        case .featured: break
        case .priceLow: list.sort { ($0.coinPrice ?? 0) < ($1.coinPrice ?? 0) }
        case .priceHigh: list.sort { ($0.coinPrice ?? 0) > ($1.coinPrice ?? 0) }
        case .name: list.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
        return list
    }

    private var selected: StoreItem? {
        allItems.first { $0.objectId == selectedId } ?? allItems.first
    }

    private var title: String {
        store.sections.first { $0.groupId == route.groupId }?.name ?? "Store"
    }

    var body: some View {
        VStack(spacing: 0) {
            if let selected {
                StoreTryOn(item: selected)
                    .padding(.top, 10)
                actionBar(selected)
                    .padding(.vertical, 14)
            }
            Divider().overlay(.white.opacity(0.08))
            ScrollView {
                VStack(spacing: 14) {
                    controls
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(items) { item in
                            Button {
                                withAnimation(.snappy) { selectedId = item.objectId }
                            } label: {
                                StoreTile(item: item, isWorn: store.isWorn(item), isSelected: item.objectId == selected?.objectId)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if items.isEmpty && store.catalog[route.groupId] != nil {
                        Text(filter == .owned ? "You don't own any yet." : "Nothing matches.")
                            .foregroundStyle(Theme.secondaryText)
                            .padding(.top, 30)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 14)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .background(Theme.background)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { CoinBalance(coins: store.coins) }
        }
        .sensoryFeedback(.selection, trigger: selectedId)
        .sheet(item: $buying) { item in
            PurchaseSheet(item: item) { await buy(item) }
                .presentationDetents([.height(380)])
                .presentationCornerRadius(28)
        }
        .alert("Something went wrong", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
        .task {
            if selectedId == nil { selectedId = route.selected ?? allItems.first { store.isWorn($0) }?.objectId }
            if store.catalog[route.groupId] == nil { await store.loadCatalog(route.groupId) }
        }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondaryText)
                    TextField("Search \(title.lowercased())", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                }
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(Capsule().fill(Theme.surface))

                Menu {
                    Picker("Sort", selection: $sort) {
                        ForEach(Sort.allCases) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(sort == .featured ? Theme.surface : Theme.accent.opacity(0.3)))
                }
                .accessibilityLabel("Sort")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Filter.allCases) { option in
                        Button {
                            withAnimation(.snappy) { filter = option }
                        } label: {
                            Text(option.rawValue)
                                .font(.system(size: 14, weight: .semibold))
                                .padding(.horizontal, 14)
                                .frame(height: 32)
                                .background(Capsule().fill(filter == option ? Theme.accent : Theme.surface))
                                .foregroundStyle(filter == option ? .black : .white)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder private func actionBar(_ item: StoreItem) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Text(item.name).font(.system(size: 22, weight: .heavy)).lineLimit(1)
                if item.isNew && !item.isOwned { StoreBadge(text: "NEW", color: Theme.leaderTag) }
            }
            .padding(.horizontal, 20)

            Group {
                if store.isWorn(item) {
                    HStack(spacing: 10) {
                        Label("In use", systemImage: "checkmark")
                            .font(.system(size: 17, weight: .bold))
                            .padding(.horizontal, 22)
                            .frame(height: 44)
                            .background(Capsule().strokeBorder(Theme.accent, lineWidth: 2))
                            .foregroundStyle(Theme.accent)
                        Button("Take off") { Task { await wear(nil, kind: item.kind) } }
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.secondaryText)
                    }
                } else if item.isOwned {
                    pill(item.kind == .avatarFrame ? "Wear it" : "Use it", color: Theme.accent) {
                        Task { await wear(item, kind: item.kind) }
                    }
                } else {
                    switch item.price {
                    case .aminoPlus:
                        Label("Amino+ members only", systemImage: "lock.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.secondaryText)
                            .frame(height: 44)
                    case .free:
                        pill("Get it free", color: Color(hex: "#4AAE8C")) { buying = item }
                    case .coins(let amount):
                        Button { buying = item } label: {
                            HStack(spacing: 10) {
                                CoinIcon(size: 30)
                                Text(amount.formatted()).font(.system(size: 22, weight: .heavy, design: .rounded))
                            }
                            .padding(.leading, 6)
                            .padding(.trailing, 22)
                            .frame(height: 44)
                            .background(Capsule().fill(Color(hex: "#4AAE8C")))
                            .foregroundStyle(.white)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Buy for \(amount) coins")
                    }
                }
            }
            .disabled(isWorking)
            .opacity(isWorking ? 0.5 : 1)
            .overlay { if isWorking { ProgressView() } }
        }
        .animation(.snappy, value: item)
    }

    private func pill(_ title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 17, weight: .bold))
                .padding(.horizontal, 30)
                .frame(height: 44)
                .background(Capsule().fill(color))
                .foregroundStyle(.black)
        }
        .buttonStyle(.plain)
    }

    private func buy(_ item: StoreItem) async -> Bool {
        do {
            try await store.purchase(item)
            return true
        } catch {
            failure = Self.message(for: error)
            return false
        }
    }

    private func wear(_ item: StoreItem?, kind: StoreItem.Kind) async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await store.wear(item, kind: kind)
        } catch {
            failure = Self.message(for: error)
        }
    }

    static func message(for error: Error) -> String {
        switch (error as? AminoError)?.code {
        case APICode.notEnoughCoins: "You don't have enough coins for this."
        case APICode.membershipRequired: "This one is for Amino+ members."
        default: error.localizedDescription
        }
    }
}

/// The picked item, on you.
struct StoreTryOn: View {
    let item: StoreItem
    @Environment(StoreModel.self) private var store

    var body: some View {
        Group {
            switch item.kind {
            case .avatarFrame:
                Avatar(url: store.me?.icon, size: 116, frame: item.frame)
                    .frame(height: 160)
                    .id(item.objectId)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            case .chatBubble:
                BubbleTryOn(item: item)
            case .stickerPack:
                RemoteImage(url: item.icon, maxPixel: 400, mode: .fit).frame(width: 140, height: 140)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// A two-line chat: someone asks, you answer in the picked bubble.
private struct BubbleTryOn: View {
    let item: StoreItem
    @Environment(StoreModel.self) private var store

    var body: some View {
        let skin = item.bubble.flatMap { BubbleSkins.shared.skin($0.bubbleId) }?.mirrored
        VStack(spacing: 10) {
            HStack(alignment: .bottom, spacing: 8) {
                Circle().fill(Theme.surfaceRaised).frame(width: 30, height: 30)
                    .overlay(Image(systemName: "person.fill").font(.system(size: 13)).foregroundStyle(Theme.secondaryText))
                ChatBubbleShell(skin: nil, isMine: false) {
                    Text("Ooh, new bubble?").foregroundStyle(.black)
                }
                Spacer(minLength: 40)
            }
            HStack(alignment: .bottom, spacing: 8) {
                Spacer(minLength: 40)
                ChatBubbleShell(skin: skin, isMine: true) {
                    Text("Yep! How does it look?").foregroundStyle(skin?.textColor ?? .white)
                }
                .id(item.objectId)
                .transition(.opacity)
                Avatar(user: store.me, size: 30)
            }
        }
        .font(.system(size: 16))
        .padding(.horizontal, 16)
        .frame(minHeight: 150)
        .task(id: item.objectId) { if let bubble = item.bubble { await BubbleSkins.shared.load(bubble) } }
    }
}

/// Confirms a purchase with the numbers: price, your coins, what's left.
private struct PurchaseSheet: View {
    let item: StoreItem
    let onBuy: () async -> Bool

    @Environment(StoreModel.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var isBuying = false
    @State private var done = false

    var body: some View {
        let price = item.coinPrice ?? 0
        let coins = store.coins ?? 0
        let short = max(0, price - coins)
        VStack(spacing: 16) {
            StoreItemArt(item: item)
                .frame(width: 96, height: 96)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surface))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.top, 26)

            Text(done ? "It's yours!" : "Buy \(item.name)?")
                .font(.system(size: 21, weight: .heavy))
                .contentTransition(.opacity)

            if !done {
                VStack(spacing: 6) {
                    row("Price", price)
                    row("Your coins", coins)
                    Divider().overlay(.white.opacity(0.1))
                    if short > 0 {
                        Text("You need \(short.formatted()) more coins.")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.unreadRed)
                    } else {
                        row("Left after", coins - price)
                    }
                }
                .padding(.horizontal, 40)
            }

            Spacer(minLength: 0)

            Button {
                if done { dismiss(); return }
                isBuying = true
                Task {
                    let ok = await onBuy()
                    isBuying = false
                    if ok { withAnimation(.snappy) { done = true } } else { dismiss() }
                }
            } label: {
                ZStack {
                    Text(done ? "Done" : (price == 0 ? "Get it" : "Buy")).opacity(isBuying ? 0 : 1)
                    if isBuying { ProgressView().tint(.black) }
                }
                .font(.system(size: 17, weight: .bold))
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Capsule().fill(short > 0 && !done ? Theme.surfaceRaised : Theme.accent))
                .foregroundStyle(short > 0 && !done ? Theme.secondaryText : .black)
            }
            .buttonStyle(.plain)
            .disabled(isBuying || (short > 0 && !done))
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
        }
        .sensoryFeedback(.success, trigger: done)
    }

    private func row(_ title: String, _ value: Int) -> some View {
        HStack {
            Text(title).foregroundStyle(Theme.secondaryText)
            Spacer()
            CoinIcon(size: 16)
            Text(value.formatted()).font(.system(size: 16, weight: .bold, design: .rounded)).monospacedDigit()
        }
        .font(.system(size: 15))
    }
}
