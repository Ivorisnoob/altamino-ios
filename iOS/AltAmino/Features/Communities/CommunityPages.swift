import AltAminoCore
import SwiftUI

/// The page under a community's tabs.
struct CommunityPageView: View {
    let home: CommunityHome
    let page: CommunityPage
    let joined: Bool
    let theme: CommunityTheme
    let compose: () -> Void
    let composeWiki: () -> Void

    var body: some View {
        switch page {
        case .featured: FeaturedPage(home: home, theme: theme)
        case .latest: PostListPage(feed: home.latest, joined: joined, compose: compose, empty: "No posts yet.")
        case .following: PostListPage(feed: home.following, joined: false, compose: compose,
                                      empty: "Posts from people you follow here show up in this feed.")
        case .publicChats: PublicChatroomsPage(list: home.publicChats)
        case .leaderboards: LeaderboardsPage(board: home.leaderboard, theme: theme)
        case .guidelines: GuidelinesPage(home: home)
        case .myChats: MyChatsPage(ndcId: home.ndcId, joined: joined)
        case .catalog: WikiCatalogSection(model: home.wiki, onCreate: joined ? composeWiki : nil).padding(.top, 12)
        case .other: EmptyView()
        }
    }
}

// MARK: - Featured

/// Pinned posts as short rows in the theme colour, then the featured posts: the first one big,
/// the rest two to a row.
private struct FeaturedPage: View {
    let home: CommunityHome
    let theme: CommunityTheme

    var body: some View {
        let pinned = home.pinned
        let posts = home.featuredPosts
        VStack(spacing: 10) {
            if !pinned.isEmpty {
                VStack(spacing: 0) {
                    ForEach(pinned) { post in
                        NavigationLink(value: PostRoute(post: post)) {
                            HStack(spacing: 8) {
                                Image(systemName: "pin.fill")
                                    .font(.system(size: 11))
                                    .rotationEffect(.degrees(35))
                                    .foregroundStyle(.white.opacity(0.7))
                                Text(post.title.isEmpty ? PostMarkup.plain(post.content) : post.title)
                                    .font(.system(size: 15, weight: .semibold))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(RowPressStyle())
                    }
                }
                .padding(.vertical, 4)
                .background(theme.deep)
            }
            if let hero = posts.first {
                NavigationLink(value: PostRoute(post: hero)) { FeaturedHeroCard(post: hero) }
                    .buttonStyle(PressableStyle())
                    .padding(.horizontal, 10)
            }
            if posts.count > 1 {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(posts.dropFirst()) { post in
                        NavigationLink(value: PostRoute(post: post)) { FeaturedTile(post: post) }
                            .buttonStyle(PressableStyle())
                    }
                }
                .padding(.horizontal, 10)
            }
            if pinned.isEmpty && posts.isEmpty {
                PageStatus(state: home.featuredState, empty: "Nothing featured yet.")
            }
        }
        .task { if home.featuredState == .idle { await home.loadFeatured() } }
    }
}

/// A featured post across the page: its picture with the title and the start of the text over it.
private struct FeaturedHeroCard: View {
    let post: Post

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color(Theme.surface)
            RemoteImage(url: post.cover, maxPixel: 1000)
                .frame(height: 290)
                .frame(maxWidth: .infinity)
                .clipped()
            LinearGradient(colors: [.clear, .clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 4) {
                Text(post.title)
                    .font(.system(size: 22, weight: .heavy))
                    .lineLimit(2)
                Text(PostMarkup.plain(post.content))
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                PostCounts(post: post).padding(.top, 4)
            }
            .foregroundStyle(.white)
            .padding(12)
        }
        .frame(height: 290)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// A smaller featured post: picture, title, counts.
private struct FeaturedTile: View {
    let post: Post

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RemoteImage(url: post.cover, maxPixel: 600)
                .frame(height: 150)
                .frame(maxWidth: .infinity)
                .clipped()
                .background(Theme.surfaceRaised)
            VStack(alignment: .leading, spacing: 6) {
                Text(post.title.isEmpty ? PostMarkup.plain(post.content) : post.title)
                    .font(.system(size: 15, weight: .bold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                PostCounts(post: post)
            }
            .padding(10)
        }
        .foregroundStyle(.white)
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// The author's face, likes and comments under a post card.
private struct PostCounts: View {
    let post: Post

    var body: some View {
        HStack(spacing: 10) {
            Avatar(user: post.author, size: 20)
            Label("\(post.likes)", systemImage: post.isLiked ? "heart.fill" : "heart")
                .foregroundStyle(post.isLiked ? Theme.unreadRed : .white.opacity(0.85))
            Label("\(post.commentsCount)", systemImage: "text.bubble")
            Spacer(minLength: 0)
        }
        .labelStyle(TightLabelStyle())
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(.white.opacity(0.85))
    }
}

// MARK: - Feeds

/// A feed of posts (Latest or Following), with a "write a post" row when you're a member.
private struct PostListPage: View {
    @Environment(AminoSession.self) private var session
    let feed: PostFeed
    let joined: Bool
    let compose: () -> Void
    let empty: String

    var body: some View {
        LazyVStack(spacing: 12) {
            if joined {
                Button(action: compose) {
                    HStack(spacing: 10) {
                        Avatar(user: session.me, size: 30)
                        Text("Write a post…").foregroundStyle(Theme.secondaryText)
                        Spacer()
                        Image(systemName: "square.and.pencil").foregroundStyle(Theme.accent)
                    }
                    .padding(12)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(PressableStyle())
            }
            ForEach(feed.posts) { post in
                NavigationLink(value: PostRoute(post: post)) { PostRow(post: post) }
                    .buttonStyle(PressableStyle())
                    .onAppear { if post.id == feed.posts.last?.id { Task { await feed.loadMore() } } }
            }
            if feed.posts.isEmpty { PageStatus(state: feed.state, empty: empty) }
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .task { if feed.state == .idle { await feed.load() } }
    }
}

// MARK: - Public chatrooms

/// Public chats as a two-column grid of picture cards, recommended or newest first.
private struct PublicChatroomsPage: View {
    let list: PublicChatList

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Spacer()
                Menu {
                    Picker("Order", selection: Binding(get: { list.order }, set: { order in Task { await list.load(order) } })) {
                        Text("Recommended").tag(AminoClient.PublicChatOrder.recommended)
                        Text("Latest").tag(AminoClient.PublicChatOrder.latest)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrowtriangle.down.fill").font(.system(size: 9))
                        Text(list.order == .recommended ? "Recommended" : "Latest")
                    }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(list.threads) { thread in
                    NavigationLink(value: ChatRoute(thread)) { PublicChatCard(thread: thread) }
                        .buttonStyle(PressableStyle())
                        .onAppear { if thread.id == list.threads.last?.id { Task { await list.loadMore() } } }
                }
            }
            if list.threads.isEmpty { PageStatus(state: list.state, empty: "No public chats yet.") }
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .task { if list.state == .idle { await list.load() } }
    }
}

/// A public chat in the grid: its background (or icon) with the host's face in the corner (and a
/// Live chip while something is live in it), then the title, member count and when it was last active.
struct PublicChatCard: View {
    @Environment(AminoSession.self) private var session
    let thread: ChatThread

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RemoteImage(url: thread.background ?? thread.icon, maxPixel: 600)
                .frame(height: 140)
                .frame(maxWidth: .infinity)
                .clipped()
                .background(Theme.surfaceRaised)
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 4) {
                        if let host = thread.host {
                            Avatar(user: host, size: 28)
                                .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                        }
                        let kind = session.lives.kind(of: thread)
                        if kind != .none { LiveChip(kind: kind) }
                    }
                    .padding(6)
                }
            VStack(alignment: .leading, spacing: 5) {
                Text(thread.title ?? "Chat")
                    .font(.system(size: 15, weight: .bold))
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Image(systemName: "person.fill").font(.system(size: 11))
                    Text("\(thread.membersCount)").font(.system(size: 14, weight: .bold))
                    Spacer(minLength: 0)
                    if let active = thread.latestActivityTime {
                        Text(active.compactAgo)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
        }
        .background(.black.opacity(0.4))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Guidelines and my chats

private struct GuidelinesPage: View {
    let home: CommunityHome

    var body: some View {
        Group {
            if let text = home.guidelines, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                RichContent(raw: text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            } else {
                PageStatus(state: home.guidelinesState, empty: "This community hasn't written its guidelines yet.")
            }
        }
        .task { await home.loadGuidelines() }
    }
}

private struct MyChatsPage: View {
    @Environment(AminoSession.self) private var session
    @Environment(ChatInbox.self) private var inbox
    let ndcId: Int
    let joined: Bool

    var body: some View {
        if joined {
            let list = inbox.list(for: ndcId)
            LazyVStack(spacing: 0) {
                ForEach(list.threads) { thread in
                    NavigationLink(value: ChatRoute(thread)) { ChatRow(thread: thread, me: session.uid) }
                        .buttonStyle(RowPressStyle())
                }
                if list.threads.isEmpty {
                    PageStatus(state: list.state, empty: "You haven't joined any chats here yet.")
                }
            }
            .padding(.top, 6)
            .task { if list.state == .idle { await list.load() } }
        } else {
            PageStatus(state: .loaded, empty: "Join the community to chat.")
        }
    }
}

/// A spinner while a page loads, its error, or what to say when it's empty.
struct PageStatus: View {
    let state: LoadState
    let empty: String

    var body: some View {
        Group {
            if state.isLoading || state == .idle {
                ProgressView()
            } else if let error = state.error {
                Text(error.message)
            } else {
                Text(empty)
            }
        }
        .font(.system(size: 15))
        .foregroundStyle(Theme.secondaryText)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.top, 50)
    }
}

extension Date {
    /// "now", "11m", "4h", "3d", "2w": how long ago, as Amino shows it on chat cards.
    var compactAgo: String {
        let seconds = max(0, Int(Date().timeIntervalSince(self)))
        switch seconds {
        case ..<60: return "now"
        case ..<3600: return "\(seconds / 60)m"
        case ..<86400: return "\(seconds / 3600)h"
        case ..<(86400 * 7): return "\(seconds / 86400)d"
        default: return "\(seconds / (86400 * 7))w"
        }
    }
}
