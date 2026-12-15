import AltAminoCore
import SwiftUI

struct MessageRow: View {
    let model: MessageRowModel
    let thread: ChatThread?
    var onRetry: () -> Void = {}
    var onDiscard: () -> Void = {}
    var onReply: () -> Void = {}

    private let avatarSize: CGFloat = 36
    @State private var showFailureActions = false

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
            }
            .frame(maxWidth: .infinity, alignment: model.isMine ? .trailing : .leading)

            if model.isMine { avatarColumn }
        }
        .padding(.horizontal, 10)
        .padding(.top, model.showsAvatar ? 8 : 2)
        .contextMenu {
            if let text = model.message.content, !text.isEmpty {
                Button { UIPasteboard.general.string = text } label: { Label("Copy", systemImage: "doc.on.doc") }
            }
            if model.entry.delivery == .sent {
                Button(action: onReply) { Label("Reply", systemImage: "arrowshape.turn.up.left") }
            }
        }
        .confirmationDialog("This message wasn't sent.", isPresented: $showFailureActions, titleVisibility: .visible) {
            Button("Try Again", action: onRetry)
            Button("Delete", role: .destructive, action: onDiscard)
        }
    }

    @ViewBuilder private var avatarColumn: some View {
        if model.showsAvatar {
            if let author = model.message.author {
                NavigationLink(value: ProfileRoute(author)) { Avatar(url: author.icon, size: avatarSize) }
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
        if let sticker = message.stickerURL {
            RemoteImage(url: sticker, maxPixel: 360, mode: .fit)
                .frame(width: 120, height: 120)
        } else if message.mediaType == 100, let url = message.mediaURL {
            ChatImage(url: url)
                .padding(model.isMine ? .trailing : .leading, BubbleShape.tailWidth)
        } else {
            bubble
        }
    }

    private var bubble: some View {
        let message = model.message
        let tail = model.showsAvatar
        return VStack(alignment: .leading, spacing: 6) {
            if let reply = message.replyTo { ReplyQuote(reply: reply, onDark: model.isMine) }
            Text(message.content ?? "")
                .font(.system(size: 16))
                .foregroundStyle(model.isMine ? .white : .black)
                .textSelection(.enabled)
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 13)
        .padding(model.isMine ? .trailing : .leading, BubbleShape.tailWidth)
        .background(
            BubbleShape(tail: tail, tailOnRight: model.isMine)
                .fill(model.isMine ? Theme.ownBubble : Theme.otherBubble)
                .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
        )
        .opacity(model.entry.delivery == .sending ? 0.7 : 1)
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
                Text(reply.content?.isEmpty == false ? reply.content! : (reply.mediaURL != nil ? "[Image]" : ""))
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
