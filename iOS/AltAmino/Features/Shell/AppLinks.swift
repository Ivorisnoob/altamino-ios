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

private struct AppLinkHandling: ViewModifier {
    let navigator: Navigator
    @Environment(AminoSession.self) private var session

    func body(content: Content) -> some View {
        content.environment(\.openURL, OpenURLAction { url in
            if let link = AppLink(url) {
                Task { await open(link, fallback: nil) }
                return .handled
            }
            if AppLink.isShareLink(url) {
                Task {
                    let link = try? await session.client.resolveLink(url)
                    await open(link, fallback: url)
                }
                return .handled
            }
            return .systemAction
        })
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
