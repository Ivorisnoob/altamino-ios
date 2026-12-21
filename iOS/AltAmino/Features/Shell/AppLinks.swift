import AltAminoCore
import SwiftUI
import UIKit

extension View {
    /// Opens Amino links inside the app on this tab's stack: ndc:// deep links directly, share
    /// links (altamino.top/p/…, /u/…) after asking the server where they lead. Other links go to
    /// the browser as before.
    func handlesAppLinks(_ navigator: Navigator) -> some View {
        modifier(AppLinkHandling(navigator: navigator))
    }
}

/// Share links already looked up this session, so opening one again is instant.
@MainActor
private enum ResolvedLinks {
    static var cache: [URL: AppLink] = [:]
}

private struct AppLinkHandling: ViewModifier {
    let navigator: Navigator
    @Environment(AminoSession.self) private var session
    /// The link being looked up. Taps while it's in flight are ignored: on a slow server each
    /// retap used to queue another lookup, and they all opened the same screen at once.
    @State private var opening: URL?

    func body(content: Content) -> some View {
        content
            .environment(\.openURL, OpenURLAction { url in
                if let link = AppLink(url) {
                    Task { await open(link, fallback: nil) }
                    return .handled
                }
                if AppLink.isShareLink(url) {
                    guard opening == nil else { return .handled }
                    if let known = ResolvedLinks.cache[url] {
                        Task { await open(known, fallback: url) }
                        return .handled
                    }
                    opening = url
                    Task {
                        let link = try? await session.client.resolveLink(url)
                        if let link { ResolvedLinks.cache[url] = link }
                        // Dropped if another screen took over meanwhile (cleared below).
                        guard opening == url else { return }
                        opening = nil
                        await open(link, fallback: url)
                    }
                    return .handled
                }
                return .systemAction
            })
            .overlay(alignment: .top) {
                if opening != nil {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small).tint(.white)
                        Text("Opening link…").font(.system(size: 14, weight: .bold))
                        Button { opening = nil } label: { Image(systemName: "xmark").font(.system(size: 12, weight: .bold)) }
                            .accessibilityLabel("Cancel")
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.snappy, value: opening)
    }

    @MainActor private func open(_ link: AppLink?, fallback: URL?) async {
        DebugLog.log("link", "open \(link.map { "\($0)" } ?? "unresolved")")
        let client = session.client
        switch link {
        case .user(let uid, let ndcId):
            navigator.push(ProfileRoute(uid: uid, ndcId: ndcId))
        case .chat(let threadId, let ndcId):
            navigator.push(ChatRoute(ndcId: ndcId, threadId: threadId))
        case .post(let id, let ndcId), .wiki(let id, let ndcId):
            let kind: Post.Kind = if case .wiki = link { .wiki } else { .blog }
            if let post = try? await client.post(ndcId: ndcId, id: id, kind: kind) {
                navigator.push(PostRoute(post: post))
            } else if let fallback {
                await UIApplication.shared.open(fallback)
            }
        case .community(let ndcId):
            if let community = try? await client.community(ndcId) {
                navigator.push(CommunityRoute(community: community))
            }
        case nil:
            if let fallback { await UIApplication.shared.open(fallback) }
        }
    }
}
