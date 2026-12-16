import AltAminoCore
import SwiftUI

struct MessageRow: View {
    let model: MessageRowModel
    let thread: ChatThread?
    var isHighlighted = false
    var onQuoteTap: (String) -> Void = { _ in }
    var onRetry: () -> Void = {}
    var onDiscard: () -> Void = {}
    var onReply: () -> Void = {}
    var onReact: (String) -> Void = { _ in }
    var onDelete: () -> Void = {}
    /// Set for your own text messages.
    var onEdit: (() -> Void)?
    var onViewStickerPack: (String) -> Void = { _ in }
    /// Saves a sticker or photo into My Stickers; nil when the account doesn't have it.
    var onSaveSticker: ((URL, String?) -> Void)? = nil

    private let avatarSize: CGFloat = 36
    @State private var showFailureActions = false
    @State private var viewingImage: URL?
    @State private var confirmDelete = false

    /// A sticker's picture, or a photo, that can go into My Stickers.
    private var savablePicture: URL? {
        let message = model.message
        let url = message.mediaType == 113 ? message.stickerURL : message.mediaType == 100 ? message.mediaURL : nil
        guard let url, url.scheme == "https" else { return nil }
        return url
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if !model.isMine { avatarColumn }

            // Full width, so the name line isn't squeezed to the bubble's width.
            VStack(alignment: model.isMine ? .trailing : .leading, spacing: 3) {
                if model.showsHeader { header }
                HStack(alignment: .center, spacing: 6) {
                    if model.isMine { deliveryMark }
                    content
                }
                .padding(model.isMine ? .leading : .trailing, 44)
                if !model.message.reactions.isEmpty {
                    ReactionPills(reactions: model.message.reactions, alignTrailing: model.isMine) { reaction in
                        onReact(reaction.value)
                    }
                    .padding(.horizontal, BubbleShape.tailWidth)
                    .padding(model.isMine ? .leading : .trailing, 44)
                }
            }
            .frame(maxWidth: .infinity, alignment: model.isMine ? .trailing : .leading)

            if model.isMine { avatarColumn }
        }
        .padding(.horizontal, 10)
        .padding(.top, model.showsAvatar ? 8 : 2)
        .messageSwipe(onReply: model.entry.delivery == .sent ? onReply : nil, onEdit: onEdit)
        .background(isHighlighted ? Theme.accent.opacity(0.18) : .clear)
        .contextMenu {
            if model.entry.delivery == .sent {
                ControlGroup {
                    ForEach(QuickReactions.all.prefix(4), id: \.self) { emoji in
                        Button(emoji) { onReact(emoji) }
                    }
                }
                .controlGroupStyle(.compactMenu)
                Menu {
                    ForEach(QuickReactions.all, id: \.self) { emoji in
                        Button(emoji) { onReact(emoji) }
                    }
                } label: { Label("React", systemImage: "face.smiling") }
                Button(action: onReply) { Label("Reply", systemImage: "arrowshape.turn.up.left") }
            }
            if let text = model.message.content, !text.isEmpty {
                Button { UIPasteboard.general.string = AltMark.plain(text) } label: { Label("Copy", systemImage: "doc.on.doc") }
            }
            if let onEdit {
                Button(action: onEdit) { Label("Edit", systemImage: "pencil") }
            }
            if let pack = model.message.stickerCollectionId {
                Button { onViewStickerPack(pack) } label: { Label("View Sticker Pack", systemImage: "square.grid.2x2") }
            }
            if let onSaveSticker, let picture = savablePicture {
                Button { onSaveSticker(picture, nil) } label: { Label("Add to My Stickers", systemImage: "star") }
            }
            if model.isMine, model.entry.delivery == .sent {
                Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
            }
        }
        .confirmationDialog("This message wasn't sent.", isPresented: $showFailureActions, titleVisibility: .visible) {
            Button("Try Again", action: onRetry)
            Button("Delete", role: .destructive, action: onDiscard)
        }
        .confirmationDialog("Delete this message for everyone?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive, action: onDelete)
        }
        .fullScreenCover(item: $viewingImage) { ImageViewer(url: $0) }
    }

    @ViewBuilder private var avatarColumn: some View {
        if model.showsAvatar {
            if let author = model.message.author {
                NavigationLink(value: ProfileRoute(author)) { Avatar(user: author, size: avatarSize) }
                    .buttonStyle(.plain)
            } else {
                Avatar(url: nil, size: avatarSize)
            }
        } else {
            Color.clear.frame(width: avatarSize, height: 1)
        }
    }

    private var header: some View {
        let author = model.message.author
        return HStack(spacing: 5) {
            Group {
                if let author {
                    NavigationLink(value: ProfileRoute(author)) { NameText(user: author) }
                        .buttonStyle(.plain)
                } else {
                    NameText(user: nil, fallback: "Member")
                }
            }
            .readableOnImages()
            if let level = author?.level, level > 0 { LevelBadge(level: level) }
            ForEach(tags, id: \.label) { RoleTag(kind: $0) }
        }
        .padding(.leading, BubbleShape.tailWidth + 2)
    }

    private var tags: [RoleTag.Kind] {
        guard let author = model.message.author else { return [] }
        var tags: [RoleTag.Kind] = []
        switch author.communityRole {
        case .leader: tags.append(.leader)
        case .curator: tags.append(.curator)
        case .agent: tags.append(.agent)
        case nil: break
        }
        if let thread {
            if thread.host?.uid == author.uid { tags.append(.host) }
            else if thread.coHostIds.contains(author.uid) { tags.append(.coHost) }
        }
        return tags
    }

    @ViewBuilder private var content: some View {
        let message = model.message
        let side: Edge.Set = model.isMine ? .trailing : .leading
        if let emoji = message.stickerEmoji {
            EmojiStickerView(emoji: emoji, size: 120)
                .padding(side, BubbleShape.tailWidth)
        } else if let sticker = message.stickerURL, sticker.scheme?.hasPrefix("http") == true || sticker.isFileURL {
            AnimatedImage(url: sticker)
                .frame(width: 120, height: 120)
                .contentShape(Rectangle())
                // Like Amino: tapping a sticker shows its pack (long-press has it in the menu too).
                .onTapGesture { if let pack = message.stickerCollectionId { onViewStickerPack(pack) } }
                .padding(side, BubbleShape.tailWidth)
        } else if message.mediaType == 113 {
            bubbleText("[Sticker]")
        } else if message.mediaType == 100, let url = message.mediaURL {
            ChatImage(url: url)
                .padding(side, BubbleShape.tailWidth)
                .onTapGesture { viewingImage = url }
        } else if let videoId = message.youtubeId {
            YouTubeCard(videoId: videoId).padding(side, BubbleShape.tailWidth)
        } else if message.isVideo, let url = message.mediaURL {
            VideoCard(url: url).padding(side, BubbleShape.tailWidth)
        } else if message.isVoiceNote {
            bubbleShell { VoiceNoteBubble(url: message.mediaURL, duration: message.duration, isMine: model.isMine) }
        } else {
            bubble
        }
    }

    private var bubble: some View {
        bubbleText(model.message.content ?? "")
    }

    private var skin: BubbleSkin? {
        guard let base = BubbleSkins.shared.skin(model.message.bubbleId) else { return nil }
        return model.isMine ? base.mirrored : base
    }

    private func bubbleText(_ text: String) -> some View {
        let skin = skin
        let onDark = skin.map { $0.textIsLight } ?? model.isMine
        return bubbleShell {
            BubbleStack(spacing: 6) {
                if let reply = model.message.replyTo {
                    ReplyQuote(reply: reply, onDark: onDark)
                        .onTapGesture { if let id = reply.messageId { onQuoteTap(id) } }
                }
                MarkText(raw: text, color: skin?.textColor ?? (model.isMine ? .white : .black), hugs: true,
                         mentions: Mentions(uids: model.message.mentionedUids, ndcId: model.message.ndcId))
                if let link = LinkDetector.links(in: text).first?.url {
                    LinkPreviewCard(url: link, onDark: onDark)
                }
                if model.message.isEdited {
                    Text("edited")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle((skin?.textColor ?? (model.isMine ? .white : .black)).opacity(0.55))
                }
            }
        }
    }

    /// The bubble around any content: the sender's skin when they have one, else the plain bubble with a tail.
    private func bubbleShell<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ChatBubbleShell(skin: skin, isMine: model.isMine, showsTail: model.showsAvatar, content: content)
            .opacity(model.entry.delivery == .sending ? 0.7 : 1)
            .task(id: model.message.bubbleId) { await BubbleSkins.shared.load(model.message.bubbleId) }
    }

    @ViewBuilder private var deliveryMark: some View {
        switch model.entry.delivery {
        case .sent:
            EmptyView()
        case .sending:
            ProgressView().controlSize(.mini).tint(.white)
        case .failed:
            Button { showFailureActions = true } label: {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.white, Theme.unreadRed)
            }
            .buttonStyle(.plain)
        }
    }
}

/// A bubble's lines stacked as wide as the widest one needs (the text, or the quoted line in a
/// reply), never wider than offered; each line then fills that width, so the quote's background
/// lines up with the text. A plain VStack would let the quote stretch the bubble to full width.
private struct BubbleStack: Layout {
    var spacing: CGFloat

    private func width(_ subviews: Subviews, offered: CGFloat?) -> CGFloat {
        subviews.map { view in
            let ideal = view.sizeThatFits(.unspecified).width
            guard let offered else { return ideal }
            return min(ideal, view.sizeThatFits(ProposedViewSize(width: offered, height: nil)).width, offered)
        }.max() ?? 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = width(subviews, offered: proposal.width)
        // Lines with nothing to show yet (a link card still loading) take no space or gap.
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }.filter { $0 > 0 }
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(0, heights.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for view in subviews {
            let size = ProposedViewSize(width: bounds.width, height: nil)
            view.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: size)
            let height = view.sizeThatFits(size).height
            if height > 0 { y += height + spacing }
        }
    }
}

/// The quoted message inside a reply.
struct ReplyQuote: View {
    let reply: ChatMessage.ReplyPreview
    var onDark: Bool

    var body: some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 1.5).fill(onDark ? .white.opacity(0.8) : Color.black.opacity(0.55)).frame(width: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text((reply.nickname ?? "Member") + ":")
                    .font(.system(size: 12, weight: .heavy).smallCaps())
                Text(reply.content?.isEmpty == false ? AltMark.plain(reply.content!)
                     : reply.stickerEmoji ?? (reply.mediaType == 113 ? "[Sticker]" : reply.mediaURL != nil ? "[Image]" : ""))
                    .font(.system(size: 13))
                    .lineLimit(1)
                    .opacity(0.8)
            }
        }
        .foregroundStyle(onDark ? .white : .black)
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((onDark ? Color.white.opacity(0.18) : Color.black.opacity(0.07)), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A photo message at its own aspect ratio, capped so tall images don't fill the screen.
struct ChatImage: View {
    let url: URL
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size(for: image).width, height: size(for: image).height)
                    .transition(.opacity)
            } else {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.white.opacity(0.12))
                    .frame(width: 200, height: 150)
                    .overlay(Image(systemName: "photo").font(.title2).foregroundStyle(.white.opacity(0.4)))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .task(id: url) {
            let loaded = await ImagePipeline.shared.load(url, maxPixel: 900)
            withAnimation(.easeOut(duration: 0.2)) { image = loaded }
        }
    }

    private func size(for image: UIImage) -> CGSize {
        let maxWidth: CGFloat = 220, maxHeight: CGFloat = 280
        let ratio = image.size.width / max(image.size.height, 1)
        var width = maxWidth
        var height = width / ratio
        if height > maxHeight { height = maxHeight; width = max(120, height * ratio) }
        return CGSize(width: width, height: height)
    }
}
