import AltAminoCore
import SwiftUI

/// A folder in a community's wiki catalog, with the folders inside it.
struct WikiFolderRoute: Hashable {
    let ndcId: Int
    let category: WikiCategory
    let subfolders: [WikiCategory]
}

/// The community's Wiki tab: its folders, All Entries, then the curated entries.
struct WikiCatalogSection: View {
    @Environment(AminoSession.self) private var session
    let model: WikiCatalogModel
    /// Members can write an entry; nil hides the row.
    var onCreate: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let onCreate {
                Button(action: onCreate) {
                    HStack(spacing: 10) {
                        Avatar(user: session.me, size: 30)
                        Text("Write a wiki entry…").foregroundStyle(Theme.secondaryText)
                        Spacer()
                        Image(systemName: "book.pages").foregroundStyle(Theme.accent)
                    }
                    .padding(12)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(PressableStyle())
            }
            let folders = model.folders
            if !folders.isEmpty || model.catalog?.allEntries != nil {
                VStack(spacing: 0) {
                    ForEach(folders) { folder in
                        NavigationLink(value: WikiFolderRoute(ndcId: model.ndcId, category: folder,
                                                              subfolders: model.catalog?.children(of: folder.categoryId) ?? [])) {
                            WikiFolderRow(folder: folder)
                        }
                        Divider().overlay(.white.opacity(0.06)).padding(.leading, 56)
                    }
                    if let all = model.catalog?.allEntries {
                        NavigationLink(value: WikiFolderRoute(ndcId: model.ndcId, category: all, subfolders: [])) {
                            WikiFolderRow(folder: all, systemImage: "books.vertical.fill")
                        }
                    }
                }
                .buttonStyle(.plain)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            Text("Featured").font(.system(size: 18, weight: .heavy))
            WikiGrid(folder: model.featured, empty: "Nothing in the catalog yet.")
        }
        .padding(.horizontal, 16)
        .task { if model.state == .idle { await model.load() } }
    }
}

/// One folder's entries and the folders inside it.
struct WikiFolderView: View {
    @Environment(AminoSession.self) private var session
    let route: WikiFolderRoute
    @State private var model: WikiFolderModel?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !route.subfolders.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(route.subfolders) { folder in
                            NavigationLink(value: WikiFolderRoute(ndcId: route.ndcId, category: folder, subfolders: [])) {
                                WikiFolderRow(folder: folder)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                if let model { WikiGrid(folder: model, empty: "No entries in this folder yet.") }
            }
            .padding(16)
        }
        .background(Theme.background)
        .navigationTitle(route.category.label)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .onAppear { if model == nil { model = WikiFolderModel(session: session, ndcId: route.ndcId, categoryId: route.category.categoryId) } }
        .refreshable { await model?.load() }
    }
}

struct WikiFolderRow: View {
    let folder: WikiCategory
    var systemImage = "folder.fill"

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let icon = folder.icon {
                    RemoteImage(url: icon, maxPixel: 120)
                } else {
                    Image(systemName: systemImage)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.accent.opacity(0.15))
                }
            }
            .frame(width: 32, height: 32)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(folder.label).font(.system(size: 16, weight: .semibold)).lineLimit(1)
            Spacer()
            Text("\(folder.itemsCount)").font(.system(size: 14)).foregroundStyle(Theme.tertiaryText)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.tertiaryText)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}

/// Entries two to a row, as square cards; the next page loads as the end comes into view.
struct WikiGrid: View {
    let folder: WikiFolderModel
    let empty: String

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(folder.entries) { entry in
                NavigationLink(value: PostRoute(post: entry)) { WikiCard(entry: entry) }
                    .buttonStyle(.plain)
                    .onAppear {
                        if entry.id == folder.entries.last?.id { Task { await folder.load(more: true) } }
                    }
            }
        }
        .overlay {
            if folder.entries.isEmpty {
                Group {
                    switch folder.state {
                    case .failed(let error): Text(error.message)
                    case .loaded: Text(empty)
                    default: ProgressView().tint(.white)
                    }
                }
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .padding(.vertical, 30)
            }
        }
        .frame(minHeight: folder.entries.isEmpty ? 90 : nil)
        .task { if folder.state == .idle { await folder.load() } }
    }
}

/// A wiki entry as a square: its cover, the title over a shade at the bottom, and likes.
struct WikiCard: View {
    let entry: Post

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let cover = entry.cover {
                    RemoteImage(url: cover, maxPixel: 500)
                } else {
                    LinearGradient(colors: [Theme.accent.opacity(0.5), Theme.surface], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.title.isEmpty ? "Untitled" : entry.title)
                        .font(.system(size: 14, weight: .heavy))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Label("\(entry.likes)", systemImage: entry.isLiked ? "heart.fill" : "heart")
                        .font(.system(size: 11, weight: .semibold))
                        .labelStyle(TightLabelStyle())
                        .opacity(0.85)
                }
                .foregroundStyle(.white)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
    }
}

/// A wiki entry's details under its title: the property rows (text, dates, star/heart/coin
/// ratings) and its keywords.
struct WikiDetails: View {
    let props: [WikiProperty]
    let keywords: [String]

    init(entry: Post) {
        props = entry.props
        keywords = entry.keywords
    }

    init(props: [WikiProperty], keywords: [String]) {
        self.props = props
        self.keywords = keywords
    }

    var body: some View {
        let rows = props.filter { !$0.title.isEmpty || !$0.value.isEmpty }
        if !rows.isEmpty || !keywords.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                if !rows.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(row.title)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Theme.secondaryText)
                                    .frame(width: 110, alignment: .leading)
                                value(row)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            if index < rows.count - 1 { Divider().overlay(.white.opacity(0.06)) }
                        }
                    }
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if !keywords.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(keywords, id: \.self) { word in
                            Text("#" + word)
                                .font(.system(size: 13, weight: .semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Theme.accent.opacity(0.15), in: Capsule())
                                .foregroundStyle(Theme.accent)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func value(_ row: WikiProperty) -> some View {
        if let level = row.level {
            let symbol = switch row.kind {
            case .hearts: "heart.fill"
            case .cost: "dollarsign.circle.fill"
            default: "star.fill"
            }
            HStack(spacing: 3) {
                ForEach(0..<5, id: \.self) { index in
                    Image(systemName: symbol)
                        .font(.system(size: 13))
                        .foregroundStyle(index < level ? (row.kind == .hearts ? AnyShapeStyle(Theme.unreadRed) : AnyShapeStyle(Theme.gold))
                                                       : AnyShapeStyle(.white.opacity(0.18)))
                }
            }
        } else if row.level == nil, row.kind != .text, row.kind != .date {
            Text("–").foregroundStyle(Theme.tertiaryText)
        } else {
            MarkText(raw: row.value.isEmpty ? "–" : row.value, size: 14)
        }
    }
}
