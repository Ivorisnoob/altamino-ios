import AltAminoCore
import SwiftUI

/// The Chats tab: a rail of Recent, Global and each community on the left, chats on the right.
struct ChatsView: View {
    @Environment(ChatInbox.self) private var inbox
    @State private var selection: Selection = .recent
    @State private var newChat = false
    @Environment(\.navigator) private var navigator

    enum Selection: Hashable {
        case recent
        case community(Int) // 0 = global
    }

    var body: some View {
        HStack(spacing: 0) {
            rail
            Divider().overlay(.white.opacity(0.06))
            list
        }
        .overlay(alignment: .bottomTrailing) {
            Button { newChat = true } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 56, height: 56)
                    .background(Theme.accent, in: Circle())
                    .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
            }
            .buttonStyle(PressableStyle())
            .padding(20)
            .accessibilityLabel("New chat")
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HomeHeader().padding(.vertical, 6).background(.bar)
        }
        .background(Theme.background)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $newChat) {
            NewChatView(ndcId: newChatCommunity) { thread in navigator.push(ChatRoute(thread)) }
        }    }

    /// New chats start in the community picked on the rail (global for Recent).
    private var newChatCommunity: Int {
        if case .community(let ndc) = selection { return ndc }
        return 0
    }

    private var rail: some View {
        ScrollView {
            VStack(spacing: 14) {
                railButton(.recent, label: "Recent") {
                    Image(systemName: "clock").font(.system(size: 20, weight: .semibold))
                }
                railButton(.community(0), label: "Global", unread: inbox.unreadCount(0)) {
                    Image(systemName: "globe").font(.system(size: 20, weight: .semibold))
                }
                Rectangle().fill(.white.opacity(0.12)).frame(width: 28, height: 1)
                ForEach(inbox.communities) { community in
                    railButton(.community(community.ndcId), label: nil, unread: inbox.unreadCount(community.ndcId)) {
                        RemoteImage(url: community.icon, maxPixel: 140)
                            .frame(width: 42, height: 42)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .frame(width: 66)
        .background(.black.opacity(0.25))
    }

    private func railButton<Icon: View>(_ value: Selection, label: String?, unread: Int = 0, @ViewBuilder icon: () -> Icon) -> some View {
        let selected = selection == value
        return Button {
            withAnimation(.snappy) { selection = value }
        } label: {
            VStack(spacing: 3) {
                icon()
                if let label { Text(label).font(.system(size: 10, weight: .semibold)) }
            }
            .frame(width: 54, height: label == nil ? 50 : 52)
            .foregroundStyle(selected ? .white : Theme.secondaryText)
            .background(selected ? .white.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topTrailing) {
                // Inside the button: the rail's scroll view clips anything past its edge.
                if unread > 0 {
                    Text(unread > 99 ? "99+" : "\(unread)")
                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                        .padding(.horizontal, 4)
                        .frame(minWidth: 17, minHeight: 17)
                        .background(Theme.unreadRed, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.background, lineWidth: 1.5))
                        .foregroundStyle(.white)
                        .fixedSize()
                }
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var list: some View {
        switch selection {
        case .recent:
            ChatThreadList(threads: inbox.recent, showCommunity: true, isLoading: inbox.state.isLoading) {
                await inbox.load()
            }
        case .community(let ndcId):
            VStack(spacing: 0) {
                if let community = inbox.community(ndcId) {
                    CommunityListHeader(community: community) { selection = .recent }
                }
                CommunityThreadList(list: inbox.list(for: ndcId))
            }
        }
    }
}

/// Amino's bar over a community's chats: its icon and name, tapping opens the community, and
/// "•••" for opening, sharing or leaving it.
private struct CommunityListHeader: View {
    @Environment(ChatInbox.self) private var inbox
    @Environment(\.navigator) private var navigator
    let community: Community
    let onLeft: () -> Void

    @State private var confirmLeave = false

    var body: some View {
        HStack(spacing: 10) {
            Button { navigator.push(CommunityRoute(community: community)) } label: {
                HStack(spacing: 10) {
                    RemoteImage(url: community.icon, maxPixel: 120)
                        .frame(width: 30, height: 30)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    Text(community.name.uppercased())
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(community.name)")

            Menu {
                Button { navigator.push(CommunityRoute(community: community)) } label: {
                    Label("Open Community", systemImage: "house")
                }
                if let link = community.link {
                    ShareLink(item: link) { Label("Share Community", systemImage: "square.and.arrow.up") }
                }
                Button(role: .destructive) { confirmLeave = true } label: {
                    Label("Leave Community", systemImage: "rectangle.portrait.and.arrow.right")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Community options")
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .frame(height: 48)
        .background(.white.opacity(0.07))
        .confirmationDialog("Leave \(community.name)?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave Community", role: .destructive) {
                Task {
                    if (try? await inbox.leave(community.ndcId)) != nil { onLeft() }
                }
            }
        }
    }
}

/// One community's joined chats, kept live by its ChatList.
struct CommunityThreadList: View {
    let list: ChatList

    var body: some View {
        ChatThreadList(threads: list.threads, showCommunity: false, isLoading: list.state.isLoading, error: list.state.error) {
            await list.load()
        } loadMore: {
            await list.loadMore()
        }
        .task(id: list.ndcId) { if list.state == .idle { await list.load() } }
    }
}

struct ChatThreadList: View {
    @Environment(AminoSession.self) private var session
    @Environment(ChatInbox.self) private var inbox
    let threads: [ChatThread]
    var showCommunity: Bool
    var isLoading: Bool
    var error: AminoError? = nil
    var refresh: () async -> Void
    var loadMore: (() async -> Void)? = nil

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(threads) { thread in
                    NavigationLink(value: ChatRoute(thread)) {
                        ChatRow(thread: thread, me: session.uid,
                                community: showCommunity ? inbox.community(thread.ndcId) : nil)
                    }
                    .buttonStyle(RowPressStyle())
                    .onAppear {
                        if thread.id == threads.last?.id, let loadMore { Task { await loadMore() } }
                    }
                }
            }
        }
        .overlay {
            if threads.isEmpty {
                if isLoading {
                    ProgressView()
                } else if let error {
                    ContentUnavailableView("Couldn't load chats", systemImage: "wifi.exclamationmark", description: Text(error.message))
                } else {
                    ContentUnavailableView("No chats yet", systemImage: "bubble.left.and.bubble.right")
                }
            }
        }
        .refreshable { await refresh() }
    }
}

/// Highlights a row while pressed.
struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.white.opacity(0.08) : .clear)
    }
}

/// A chat in a list: picture, title (with a LIVE tag while a voice chat or the like runs),
/// last message, time, unread dot.
struct ChatRow: View {
    @Environment(AminoSession.self) private var session
    let thread: ChatThread
    let me: String?
    var community: Community?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 3) {
                RemoteImage(url: thread.displayIcon(me: me), maxPixel: 160)
                    .frame(width: 50, height: 50)
                    .clipShape(thread.kind == .privateChat ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 10, style: .continuous)))
                    .overlay(alignment: .bottomTrailing) {
                        if let community {
                            RemoteImage(url: community.icon, maxPixel: 60)
                                .frame(width: 18, height: 18)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Theme.background, lineWidth: 1.5))
                                .offset(x: 4, y: 4)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if thread.hasUnread {
                            Circle().fill(Theme.unreadRed).frame(width: 11, height: 11)
                                .overlay(Circle().strokeBorder(Theme.background, lineWidth: 2))
                                .offset(x: 3, y: -3)
                        }
                    }
                if thread.isPublic {
                    Text("Public Chatroom")
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(Theme.tertiaryText)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .frame(width: 58)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if session.lives.kind(of: thread) != .none {
                        LiveBadge().alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                    }
                    Text(thread.displayTitle(me: me))
                        .font(.system(size: 16, weight: .bold))
                        .lineLimit(1)
                    if thread.doNotDisturb {
                        Image(systemName: "bell.slash.fill").font(.system(size: 11)).foregroundStyle(Theme.tertiaryText)
                    }
                    if thread.isPinned {
                        Image(systemName: "pin.fill").font(.system(size: 11)).foregroundStyle(Theme.tertiaryText)
                    }
                    Spacer(minLength: 6)
                    Text(TimeText.relative(thread.latestActivityTime))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.tertiaryText)
                        .fixedSize()
                }
                Text(preview)
                    .font(.system(size: 14))
                    .foregroundStyle(thread.hasUnread ? .white.opacity(0.85) : Theme.secondaryText)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private var preview: String {
        guard let last = thread.lastMessage else { return AltMark.plain(thread.content ?? "") }
        let body: String
        switch last.mediaType {
        case 100: body = "[Image]"
        case 103: body = "[Video]"
        case 110: body = "[Voice note]"
        case 113: body = last.stickerEmoji ?? "[Sticker]"
        default: body = AltMark.plain(last.content ?? "")
        }
        if thread.kind != .privateChat, let name = thread.lastMessageAuthorName, last.uid != me {
            return "\(name): \(body)"
        }
        return body
    }
}

