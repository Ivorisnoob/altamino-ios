import AltAminoCore
import LinkPresentation
import SwiftUI
import UIKit

/// What a link card shows.
struct LinkPreview: Sendable {
    enum Kind: Sendable { case web, profile, post, chat, community }

    var kind: Kind
    var title: String
    var subtitle: String
    var image: UIImage?
    var imageURL: URL?
    /// Avatars and community icons are round or rounded squares beside the text; web pictures sit on top.
    var isIcon: Bool { kind != .web }
}

/// Fetches link cards once per URL and keeps them for the session. Web pages go through
/// LinkPresentation; Amino links (ndc:// and share links) show the profile, post, chat or
/// community they lead to.
@MainActor
final class LinkPreviews {
    static let shared = LinkPreviews()

    private var done: [URL: LinkPreview?] = [:]
    private var running: [URL: Task<LinkPreview?, Never>] = [:]

    func cached(_ url: URL) -> LinkPreview?? { done[url] }

    func preview(_ url: URL, session: AminoSession) async -> LinkPreview? {
        if let hit = done[url] { return hit }
        if let task = running[url] { return await task.value }
        let task = Task { await Self.fetch(url, session: session) }
        running[url] = task
        let result = await task.value
        running[url] = nil
        done[url] = result
        DebugLog.log("link", result == nil ? "no preview for \(url.absoluteString)" : "preview \(url.host ?? url.absoluteString)")
        return result
    }

    private static func fetch(_ url: URL, session: AminoSession) async -> LinkPreview? {
        var link = AppLink(url)
        if link == nil, AppLink.isShareLink(url) { link = try? await session.client.resolveLink(url) }
        if let link { return await amino(link, session: session) }
        guard url.scheme?.hasPrefix("http") == true else { return nil }
        return await web(url)
    }

    private static func amino(_ link: AppLink, session: AminoSession) async -> LinkPreview? {
        let client = session.client
        switch link {
        case .user(let uid, let ndcId):
            guard let user = try? await client.profile(uid: uid, ndcId: ndcId) else { return nil }
            return LinkPreview(kind: .profile, title: user.nickname, subtitle: "Profile", imageURL: user.icon)
        case .post(let id, let ndcId), .wiki(let id, let ndcId):
            let kind: Post.Kind = if case .wiki = link { .wiki } else { .blog }
            guard let post = try? await client.post(ndcId: ndcId, id: id, kind: kind) else { return nil }
            return LinkPreview(kind: .post, title: post.title.isEmpty ? (post.isWiki ? "Wiki" : "Post") : post.title,
                               subtitle: post.isWiki ? "Wiki" : "Post", imageURL: post.cover)
        case .chat(let threadId, let ndcId):
            guard let thread = try? await client.chat(ndcId: ndcId, threadId: threadId) else { return nil }
            return LinkPreview(kind: .chat, title: thread.title ?? "Chat", subtitle: "Chat · \(thread.membersCount) members", imageURL: thread.icon)
        case .community(let ndcId):
            guard let community = try? await client.community(ndcId) else { return nil }
            return LinkPreview(kind: .community, title: community.name, subtitle: "Community", imageURL: community.icon)
        }
    }

    private static func web(_ url: URL) async -> LinkPreview? {
        let (title, image) = await withCheckedContinuation { (done: CheckedContinuation<(String?, UIImage?), Never>) in
            let provider = LPMetadataProvider()
            provider.timeout = 10
            provider.shouldFetchSubresources = true
            provider.startFetchingMetadata(for: url) { metadata, _ in
                let title = metadata?.title
                guard let imageProvider = metadata?.imageProvider, imageProvider.canLoadObject(ofClass: UIImage.self) else {
                    return done.resume(returning: (title, nil))
                }
                imageProvider.loadObject(ofClass: UIImage.self) { object, _ in
                    done.resume(returning: (title, (object as? UIImage).flatMap { $0.preparingThumbnail(of: thumbSize($0)) }))
                }
            }
        }
        guard let title, !title.isEmpty else { return nil }
        let host = url.host?.replacingOccurrences(of: "www.", with: "") ?? url.absoluteString
        return LinkPreview(kind: .web, title: title, subtitle: host, image: image)
    }

    /// At most 600 px wide, keeping the shape.
    nonisolated private static func thumbSize(_ image: UIImage) -> CGSize {
        let scale = min(1, 600 / max(1, image.size.width))
        return CGSize(width: image.size.width * scale, height: image.size.height * scale)
    }
}

/// The card under a message's text for the first link in it. It takes no space until there's
/// something to show, and a tap opens the link the same way tapping the link does.
struct LinkPreviewCard: View {
    let url: URL
    var onDark: Bool

    @Environment(AminoSession.self) private var session
    @Environment(\.openURL) private var openURL
    @State private var preview: LinkPreview?

    init(url: URL, onDark: Bool) {
        self.url = url
        self.onDark = onDark
        _preview = State(initialValue: LinkPreviews.shared.cached(url) ?? nil)
    }

    var body: some View {
        // Always a real view, even before anything loads: an empty Group gives the task nothing
        // to hang on, so it never ran.
        Group {
            if let preview { card(preview).transition(.opacity) } else { Color.clear.frame(width: 0, height: 0) }
        }
        .task(id: url) {
            guard preview == nil, LinkPreviews.shared.cached(url) == nil else { return }
            let loaded = await LinkPreviews.shared.preview(url, session: session)
            withAnimation(.easeOut(duration: 0.2)) { preview = loaded }
        }
    }

    private func card(_ preview: LinkPreview) -> some View {
        Button { openURL(url) } label: {
            VStack(alignment: .leading, spacing: 0) {
                if !preview.isIcon, let image = preview.image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 130)
                        .frame(maxWidth: .infinity)
                        .clipped()
                }
                HStack(spacing: 10) {
                    if preview.isIcon {
                        RemoteImage(url: preview.imageURL, maxPixel: 120)
                            .frame(width: 40, height: 40)
                            .clipShape(preview.kind == .profile ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 9, style: .continuous)))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(preview.title)
                            .font(.system(size: 14, weight: .bold))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(preview.subtitle)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                            .opacity(0.65)
                    }
                    Spacer(minLength: 0)
                }
                .padding(8)
            }
            .foregroundStyle(onDark ? .white : .black)
            .frame(width: 240, alignment: .leading)
            .background((onDark ? Color.white.opacity(0.16) : Color.black.opacity(0.07)), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
