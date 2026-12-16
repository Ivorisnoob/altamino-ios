import AltAminoCore
import SwiftUI

struct PostRoute: Hashable {
    let post: Post
    static func == (a: Self, b: Self) -> Bool { a.post.id == b.post.id }
    func hash(into h: inout Hasher) { h.combine(post.id) }
}

/// A post in a feed: author, title, a preview of the text, the cover and counts.
struct PostRow: View {
    let post: Post

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Avatar(user: post.author, size: 30)
                NameText(user: post.author, fallback: "Member", font: .system(size: 14, weight: .bold))
                if let level = post.author?.level, level > 0 { LevelBadge(level: level) }
                Spacer()
                Text(TimeText.relative(post.createdTime))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.tertiaryText)
            }
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    let title = post.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !title.isEmpty {
                        Text(title).font(.system(size: 17, weight: .heavy)).lineLimit(2)
                    }
                    let preview = PostMarkup.plain(AltMark.plain(post.content))
                    if !preview.isEmpty {
                        Text(preview)
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(3)
                    }
                }
                Spacer(minLength: 0)
                if let cover = post.cover {
                    RemoteImage(url: cover, maxPixel: 300)
                        .frame(width: 86, height: 86)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            HStack(spacing: 16) {
                Label("\(post.likes)", systemImage: post.isLiked ? "heart.fill" : "heart")
                    .foregroundStyle(post.isLiked ? Theme.unreadRed : Theme.secondaryText)
                Label("\(post.commentsCount)", systemImage: "bubble.right")
                    .foregroundStyle(Theme.secondaryText)
            }
            .font(.system(size: 13, weight: .semibold))
            .labelStyle(TightLabelStyle())
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle())
    }
}

struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon; configuration.title }
    }
}

/// A full post: its cover, formatted text and pictures, likes and comments.
struct PostDetailView: View {
    @Environment(AminoSession.self) private var session
    let route: PostRoute
    @State private var model: PostModel?

    var body: some View {
        Group {
            if let model { PostDetailContent(model: model) } else { Theme.background }
        }
        .onAppear { if model == nil { model = PostModel(session: session, post: route.post) } }
        .toolbar(.hidden, for: .tabBar)
    }
}

private struct PostDetailContent: View {
    @Environment(AminoSession.self) private var session
    let model: PostModel
    @State private var draft = ""
    @State private var isSending = false
    @State private var viewingImage: URL?
    @FocusState private var composing: Bool

    private var post: Post { model.post }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if let cover = post.cover, !post.content.contains("[IMG=") || post.media.isEmpty {
                    RemoteImage(url: cover, maxPixel: 1400)
                        .frame(height: 230)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .onTapGesture { viewingImage = cover }
                }
                if let author = post.author {
                    NavigationLink(value: ProfileRoute(author)) {
                        HStack(spacing: 10) {
                            Avatar(user: author, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    NameText(user: author, font: .system(size: 15, weight: .bold))
                                    if author.level > 0 { LevelBadge(level: author.level) }
                                }
                                Text(post.createdTime.formatted(date: .abbreviated, time: .shortened))
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.tertiaryText)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                if !post.title.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(post.title).font(.system(size: 24, weight: .heavy)).textSelection(.enabled)
                }
                PostBody(post: post) { viewingImage = $0 }

                HStack(spacing: 18) {
                    Button { Task { await model.toggleLike() } } label: {
                        Label("\(post.likes)", systemImage: post.isLiked ? "heart.fill" : "heart")
                            .foregroundStyle(post.isLiked ? Theme.unreadRed : .white)
                            .symbolEffect(.bounce, value: post.isLiked)
                    }
                    .buttonStyle(.plain)
                    .sensoryFeedback(.impact(weight: .light), trigger: post.isLiked)
                    Label("\(post.commentsCount)", systemImage: "bubble.right")
                }
                .font(.system(size: 16, weight: .bold))
                .labelStyle(TightLabelStyle())
                .padding(.vertical, 6)

                Divider().overlay(.white.opacity(0.08))
                Text("Comments").font(.system(size: 18, weight: .heavy))
                ForEach(model.comments) { comment in
                    WallCommentRow(comment: comment, ndcId: post.ndcId, isProfileOwner: comment.author?.uid == post.author?.uid, canLike: false) {}
                        .padding(.horizontal, -16)
                        .onAppear {
                            if comment.id == model.comments.last?.id { Task { await model.loadComments(more: true) } }
                        }
                }
                if model.comments.isEmpty {
                    Text(model.commentsState.isLoading || model.commentsState == .idle ? "Loading comments…" : "No comments yet.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background)
        .navigationTitle("Post")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .safeAreaInset(edge: .bottom, spacing: 0) { composer }
        .task { await model.load() }
        .refreshable { await model.load() }
        .fullScreenCover(item: $viewingImage) { ImageViewer(url: $0) }
        .alert("Something went wrong", isPresented: Binding(get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(model.actionError?.message ?? "") }
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Add a comment…", text: $draft, axis: .vertical)
                .lineLimit(1...4)
                .focused($composing)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button {
                    isSending = true
                    Task {
                        if await model.comment(draft) { draft = ""; composing = false }
                        isSending = false
                    }
                } label: {
                    ZStack {
                        Image(systemName: "arrow.up").opacity(isSending ? 0 : 1)
                        if isSending { ProgressView().controlSize(.small).tint(.white) }
                    }
                    .font(.system(size: 17, weight: .bold))
                    .frame(width: 38, height: 38)
                    .background(Theme.ownBubble, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(isSending)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
        .animation(.snappy(duration: 0.2), value: draft.isEmpty)
    }
}

/// A post's text with AltMark and [IMG] pictures; pictures not placed in the text follow it.
struct PostBody: View {
    let post: Post
    let onImage: (URL) -> Void

    /// Runs of text, with the pictures that [IMG=key] lines place between them.
    private enum Piece { case text(String), image(String) }

    private static func pieces(_ content: String) -> [Piece] {
        var out: [Piece] = []
        var run: [String] = []
        for line in content.components(separatedBy: "\n") {
            if let key = imageKey(line) {
                if !run.isEmpty { out.append(.text(run.joined(separator: "\n"))); run = [] }
                out.append(.image(key))
            } else {
                run.append(line)
            }
        }
        if !run.isEmpty { out.append(.text(run.joined(separator: "\n"))) }
        return out
    }

    /// The key of a line that is only "[IMG=key]".
    private static func imageKey(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.count > 6, trimmed.uppercased().hasPrefix("[IMG="), trimmed.hasSuffix("]") else { return nil }
        return String(trimmed.dropFirst(5).dropLast())
    }

    var body: some View {
        let pieces = Self.pieces(post.content)
        let byKey = Dictionary(post.media.compactMap { item in item.key.map { ($0, item) } }, uniquingKeysWith: { a, _ in a })
        let placed = Set(pieces.compactMap { if case .image(let key) = $0 { key } else { nil } })
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                switch piece {
                case .image(let key):
                    if let url = byKey[key]?.url { picture(url) }
                case .text(let text):
                    MarkText(raw: text, size: 16, selectable: true)
                }
            }
            ForEach(post.media.filter { $0.isImage && !placed.contains($0.key ?? "-") && $0.url != post.cover }, id: \.self) { item in
                if let url = item.url { picture(url) }
            }
        }
    }

    private func picture(_ url: URL) -> some View {
        AspectImage(url: url)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.vertical, 4)
            .onTapGesture { onImage(url) }
    }
}
