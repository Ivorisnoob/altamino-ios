import AltAminoCore
import SwiftUI

/// Opens one section of the store, optionally with an item already picked.
struct StoreSectionRoute: Hashable {
    let groupId: String
    var selected: String?
}

/// The Store tab: same order as the official store (banner, then a 3×2 grid per section with
/// See All). Modernised: the banner shows your own avatar wearing frames, bubbles are previewed
/// with their real skin instead of a blank cover, and owned items get their own row.
struct StoreView: View {
    @Environment(StoreModel.self) private var store
    @Environment(\.navigator) private var navigator

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                StoreBanner()
                    .padding(.horizontal, 16)
                    .padding(.top, 8)

                if !store.owned.isEmpty { myItems }

                ForEach(store.sections) { section in
                    sectionView(section)
                }

                content
            }
            .padding(.bottom, 24)
        }
        .background(Theme.background)
        .navigationTitle("Store")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { CoinBalance(coins: store.coins) }
        }
        .refreshable { await store.load() }
        .task { if store.sections.isEmpty { await store.load() } }
    }

    @ViewBuilder private var content: some View {
        switch store.state {
        case .failed(let error) where store.sections.isEmpty:
            ContentUnavailableView {
                Label("Couldn't load the store", systemImage: "wifi.exclamationmark")
            } description: {
                Text(error.message)
            } actions: {
                Button("Try Again") { Task { await store.load() } }
            }
            .padding(.top, 40)
        case .loading where store.sections.isEmpty:
            ProgressView().padding(.top, 60)
        default:
            if !store.sections.isEmpty {
                Text("More coming soon…")
                    .font(.footnote)
                    .foregroundStyle(Theme.tertiaryText)
                    .padding(.top, 20)
            }
        }
    }

    private var myItems: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("My Items")
                .font(.system(size: 20, weight: .heavy))
                .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(store.owned) { item in
                        Button {
                            navigator.push(StoreSectionRoute(groupId: item.kind.groupId, selected: item.objectId))
                        } label: {
                            StoreTile(item: item, isWorn: store.isWorn(item)).frame(width: 96)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.top, 22)
    }

    private func sectionView(_ section: StoreSection) -> some View {
        VStack(spacing: 14) {
            Button {
                navigator.push(StoreSectionRoute(groupId: section.groupId))
            } label: {
                HStack(spacing: 12) {
                    StoreSectionIcon(groupId: section.groupId)
                    Text(section.name).font(.system(size: 20, weight: .heavy))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.tertiaryText)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(section.preview) { item in
                    Button {
                        navigator.push(StoreSectionRoute(groupId: section.groupId, selected: item.objectId))
                    } label: {
                        StoreTile(item: item, isWorn: store.isWorn(item))
                    }
                    .buttonStyle(.plain)
                }
            }

            if section.count > section.preview.count {
                Button {
                    navigator.push(StoreSectionRoute(groupId: section.groupId))
                } label: {
                    HStack(spacing: 4) {
                        Text("SEE ALL (\(section.count))")
                        Image(systemName: "chevron.right")
                    }
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surface.opacity(0.6)))
        .padding(.horizontal, 12)
        .padding(.top, 18)
    }
}

/// The round icon beside a section's name.
struct StoreSectionIcon: View {
    let groupId: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 34, height: 34)
            .background(Circle().fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
    }

    private var symbol: String {
        switch groupId {
        case "avatar-frame": "person.crop.circle.badge.checkmark"
        case "chat-bubble": "text.bubble.fill"
        default: "face.smiling.inverse"
        }
    }

    private var colors: [Color] {
        switch groupId {
        case "avatar-frame": [Color(hex: "#7B5CF0"), Color(hex: "#3DDBB4")]
        case "chat-bubble": [Color(hex: "#E85CC0"), Color(hex: "#7B5CF0")]
        default: [Color(hex: "#F5B93C"), Color(hex: "#E8603D")]
        }
    }
}

/// The banner at the top: the official one advertises frames on stock photos; this one puts
/// three of the store's frames on your own avatar.
private struct StoreBanner: View {
    @Environment(StoreModel.self) private var store

    var body: some View {
        let frames = (store.sections.first { $0.groupId == StoreItem.Kind.avatarFrame.groupId }?.preview ?? [])
            .compactMap(\.frame).prefix(3)
        VStack(spacing: 14) {
            VStack(spacing: 2) {
                Text("MAKE IT YOURS")
                    .font(.system(size: 12, weight: .heavy))
                    .tracking(1.5)
                    .foregroundStyle(.white.opacity(0.7))
                Text("Frames & Bubbles")
                    .font(.system(size: 26, weight: .black))
            }
            HStack(spacing: 26) {
                ForEach(Array(frames.enumerated()), id: \.offset) { index, frame in
                    Avatar(url: store.me?.icon, size: index == 1 ? 72 : 58, frame: frame)
                }
            }
            .frame(height: 96)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: "#3B2A8C"), Color(hex: "#6440E8"), Color(hex: "#9B5CF0")],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(alignment: .topTrailing) {
            Circle().fill(.white.opacity(0.08)).frame(width: 120).offset(x: 30, y: -40).clipped()
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
