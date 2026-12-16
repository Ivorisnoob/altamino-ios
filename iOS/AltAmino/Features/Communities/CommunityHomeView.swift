import AltAminoCore
import SwiftUI

/// A community: its cover and details, joining or leaving, your chats there and its public chats.
struct CommunityHomeView: View {
    @Environment(AminoSession.self) private var session
    @Environment(ChatInbox.self) private var inbox
    @Environment(\.dismiss) private var dismiss
    let community: Community

    @State private var tab: Tab = .posts
    @State private var feed: PostFeed?
    @State private var wiki: WikiCatalogModel?
    @State private var composing = false
    @State private var publicChats: [ChatThread] = []
    @State private var publicState: LoadState = .idle
    @State private var isJoining = false
    @State private var confirmLeave = false
    @State private var error: String?

    enum Tab: Hashable { case posts, wiki, myChats, publicChats }

    private var joined: Bool { inbox.isJoined(community.ndcId) }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                Picker("Show", selection: $tab) {
                    Text("Posts").tag(Tab.posts)
                    Text("Wiki").tag(Tab.wiki)
                    if joined { Text("My Chats").tag(Tab.myChats) }
                    Text(joined ? "Public" : "Public Chats").tag(Tab.publicChats)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                if tab == .posts {
                    posts
                } else if tab == .wiki {
                    if let wiki { WikiCatalogSection(model: wiki) }
                } else if tab == .myChats && joined {
                    let list = inbox.list(for: community.ndcId)
                    threadRows(list.threads, isLoading: list.state.isLoading, empty: "You haven't joined any chats here yet.")
                        .task { if list.state == .idle { await list.load() } }
                } else {
                    threadRows(publicChats, isLoading: publicState.isLoading || publicState == .idle, empty: "No public chats yet.")
                        .task { await loadPublic() }
                }
            }
            .padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .background(Theme.background)
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .top) { topBar }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .onAppear {
            if feed == nil { feed = PostFeed(session: session, ndcId: community.ndcId) }
            if wiki == nil { wiki = WikiCatalogModel(session: session, ndcId: community.ndcId) }
        }
        .refreshable {
            switch tab {
            case .posts: await feed?.load()
            case .wiki: await wiki?.load()
            case .myChats: await inbox.list(for: community.ndcId).load()
            case .publicChats: await loadPublic(force: true)
            }
        }
        .confirmationDialog("Leave \(community.name)?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave Community", role: .destructive) {
                Task {
                    do { try await inbox.leave(community.ndcId); tab = .posts } catch { self.error = AminoError.wrap(error).message }
                }
            }
        }
        .alert("Something went wrong", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
    }

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .bold))
                    .frame(width: 38, height: 38)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            Spacer()
            if joined {
                Menu {
                    if let url = community.link {
                        ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
                    }
                    Button(role: .destructive) { confirmLeave = true } label: { Label("Leave Community", systemImage: "rectangle.portrait.and.arrow.right") }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 18, weight: .bold))
                        .frame(width: 38, height: 38)
                        .background(.ultraThinMaterial, in: Circle())
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
    }

    private var header: some View {
        ZStack(alignment: .bottomLeading) {
            RemoteImage(url: community.cover ?? community.icon, maxPixel: 1200)
                .frame(height: 280)
                .frame(maxWidth: .infinity)
                .clipped()
                .overlay(LinearGradient(colors: [.black.opacity(0.4), .clear, Theme.background], startPoint: .top, endPoint: .bottom))

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .bottom, spacing: 12) {
                    RemoteImage(url: community.icon, maxPixel: 240)
                        .frame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.9), lineWidth: 2))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(community.name)
                            .font(.system(size: 24, weight: .heavy))
                            .lineLimit(2)
                        Text("\(community.membersCount.formatted()) members")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    .readableOnImages()
                }
                if !community.tagline.isEmpty {
                    Text(community.tagline)
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(3)
                }
                if !joined {
                    Button {
                        isJoining = true
                        Task {
                            do {
                                try await inbox.join(community)
                                tab = .myChats
                            } catch {
                                self.error = AminoError.wrap(error).message
                            }
                            isJoining = false
                        }
                    } label: {
                        ZStack {
                            Text("Join Community").font(.system(size: 16, weight: .heavy)).opacity(isJoining ? 0 : 1)
                            if isJoining { ProgressView().tint(.black) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(.black)
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(isJoining)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder private var posts: some View {
        if let feed {
            LazyVStack(spacing: 12) {
                if joined {
                    Button { composing = true } label: {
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
                    .sheet(isPresented: $composing) { ComposePostView(feed: feed, communityName: community.name) }
                }
                ForEach(feed.posts) { post in
                    NavigationLink(value: PostRoute(post: post)) { PostRow(post: post) }
                        .buttonStyle(PressableStyle())
                        .onAppear { if post.id == feed.posts.last?.id { Task { await feed.loadMore() } } }
                }
                if feed.posts.isEmpty {
                    Group {
                        if feed.state.isLoading || feed.state == .idle { ProgressView() }
                        else { Text(feed.state.error?.message ?? "No posts yet.").foregroundStyle(Theme.secondaryText) }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                }
            }
            .padding(.horizontal, 16)
            .task { if feed.state == .idle { await feed.load() } }
        }
    }

    @ViewBuilder private func threadRows(_ threads: [ChatThread], isLoading: Bool, empty: String) -> some View {
        if threads.isEmpty {
            Group {
                if isLoading { ProgressView() } else { Text(empty).foregroundStyle(Theme.secondaryText) }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 40)
        } else {
            LazyVStack(spacing: 0) {
                ForEach(threads) { thread in
                    NavigationLink(value: ChatRoute(thread)) {
                        ChatRow(thread: thread, me: session.uid)
                    }
                    .buttonStyle(RowPressStyle())
                }
            }
        }
    }

    private func loadPublic(force: Bool = false) async {
        guard force || publicState == .idle else { return }
        publicState = .loading
        do {
            publicChats = try await session.client.publicChats(ndcId: community.ndcId, size: 50)
            publicState = .loaded
        } catch {
            publicState = .failed(.wrap(error))
        }
    }
}
