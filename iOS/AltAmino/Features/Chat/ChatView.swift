import AltAminoCore
import SwiftUI

/// An open chat: the chat's background, its messages, and the message bar.
struct ChatView: View {
    @Environment(AminoSession.self) private var session
    let route: ChatRoute
    @State private var room: ChatRoom?

    var body: some View {
        Group {
            if let room {
                ChatContent(room: room, fallbackThread: route.thread)
            } else {
                Color.clear
            }
        }
        .background { ChatBackground(url: (room?.thread ?? route.thread)?.background) }
        .onAppear {
            if room == nil {
                room = session.chatRoom(ndcId: route.ndcId, threadId: route.threadId, thread: route.thread)
            }
            room?.isVisible = true
        }
        .onDisappear { room?.isVisible = false }
        .toolbar(.hidden, for: .tabBar)
    }
}

/// The chat's own background, dimmed so bubbles and names stay readable.
struct ChatBackground: View {
    let url: URL?

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#1C1A2E"), Color(hex: "#0F0F14")], startPoint: .top, endPoint: .bottom)
            if let url {
                RemoteImage(url: url, maxPixel: 1400)
                Color.black.opacity(0.28)
            }
        }
        .ignoresSafeArea()
    }
}

private struct ChatContent: View {
    @Environment(AminoSession.self) private var session
    let room: ChatRoom
    let fallbackThread: ChatThread?

    @State private var draft = ""
    @State private var replyingTo: ChatMessage?
    @State private var atBottom = true
    @State private var sentCount = 0
    /// Hidden until the first page is scrolled to the newest message, so it never flashes the top.
    @State private var positioned = false
    @Environment(\.dismiss) private var dismiss
    @State private var settings: ChatSettings?
    @FocusState private var inputFocused: Bool

    private var thread: ChatThread? { room.thread ?? fallbackThread }
    private var isGroup: Bool { thread.map { $0.kind != .privateChat } ?? true }

    var body: some View {
        let rows = ChatLayout.rows(room.entries, me: session.uid, isGroup: isGroup)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    if room.hasOlder && !room.entries.isEmpty {
                        ProgressView()
                            .tint(.white)
                            .padding(.vertical, 12)
                            .onAppear { loadOlder(proxy: proxy, firstId: rows.first?.id) }
                    }
                    ForEach(rows) { row in
                        rowView(row).id(row.id)
                    }
                    Color.clear.frame(height: 6)
                        .id("bottom")
                        .onAppear { atBottom = true }
                        .onDisappear { atBottom = false }
                }
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .opacity(positioned ? 1 : 0)
            .onAppear { positionAtBottom(proxy) }
            .onChange(of: room.entries.isEmpty) { _, _ in positionAtBottom(proxy) }
            .overlay {
                if room.entries.isEmpty {
                    if let error = room.state.error {
                        ContentUnavailableView {
                            Label("Couldn't open this chat", systemImage: "wifi.exclamationmark")
                        } description: { Text(error.message) } actions: {
                            Button("Try Again") { Task { await room.load() } }
                        }
                    } else {
                        ProgressView().tint(.white)
                    }
                }
            }
            .onChange(of: room.entries.last?.id) { _, _ in
                guard positioned else { return }
                guard atBottom || room.entries.last?.message.uid == session.uid else { return }
                withAnimation(.snappy) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                ChatHeader(title: title, onBack: { dismiss() }, onSettings: room.thread == nil ? nil : {
                    settings = ChatSettings(session: session, room: room)
                })
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ChatInputBar(
                    draft: $draft,
                    replyingTo: $replyingTo,
                    typingNames: room.typingUsers.map(\.nickname),
                    focused: $inputFocused,
                    onTyping: { room.userIsTyping() },
                    onSend: send
                )
            }
        }
        .task { if room.state == .idle { await room.load() } }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $settings) { ChatSettingsView(settings: $0) }
        .onChange(of: settings?.hasLeft) { _, left in
            // Leaving closes the settings and the chat together.
            if left == true { settings = nil; dismiss() }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: sentCount)
    }

    /// Jumps to the newest message once there is something to show, then reveals the list.
    private func positionAtBottom(_ proxy: ScrollViewProxy) {
        guard !positioned, !room.entries.isEmpty else { return }
        Task { @MainActor in
            proxy.scrollTo("bottom", anchor: .bottom)
            // Lazy rows settle their heights over a frame or two; land again once they have.
            try? await Task.sleep(for: .milliseconds(60))
            proxy.scrollTo("bottom", anchor: .bottom)
            withAnimation(.easeOut(duration: 0.15)) { positioned = true }
        }
    }

    private var title: String {
        guard let thread else { return "" }
        let name = thread.displayTitle(me: session.uid)
        return thread.kind == .privateChat ? name : "\(name) (\(thread.membersCount))"
    }

    @ViewBuilder private func rowView(_ row: ChatLayout.Row) -> some View {
        switch row {
        case .separator(_, let date):
            Text(TimeText.separator(date))
                .font(.system(size: 13, weight: .bold))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.black.opacity(0.28), in: Capsule())
                .padding(.vertical, 10)
        case .system(_, let text):
            Text(text)
                .font(.system(size: 13, weight: .semibold))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
                .padding(.vertical, 6)
                .readableOnImages()
        case .message(let model):
            MessageRow(
                model: model,
                thread: thread,
                onRetry: { Task { await room.retry(model.entry) } },
                onDiscard: { room.discard(model.entry) },
                onReply: {
                    replyingTo = model.message
                    inputFocused = true
                }
            )
        }
    }

    private func send() {
        let text = draft
        let reply = replyingTo
        draft = ""
        replyingTo = nil
        sentCount += 1
        Task { await room.send(text, replyTo: reply) }
    }

    private func loadOlder(proxy: ScrollViewProxy, firstId: String?) {
        Task {
            await room.loadOlder()
            // Keep the message that was at the top where it was.
            if let firstId { proxy.scrollTo(firstId, anchor: .top) }
        }
    }
}

/// Amino's chat header: back, the chat's name (and member count), on frosted glass.
struct ChatHeader: View {
    let title: String
    let onBack: () -> Void
    var onSettings: (() -> Void)?

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 20, weight: .bold))
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")

            Text(title)
                .font(.system(size: 19, weight: .heavy))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let onSettings {
                Button(action: onSettings) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .frame(width: 40, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Chat settings")
            }
        }
        .foregroundStyle(.white)
        .readableOnImages()
        .padding(.leading, 4)
        .padding(.trailing, 6)
        .frame(height: 50)
        .background(.ultraThinMaterial.opacity(0.85), ignoresSafeAreaEdges: .top)
    }
}

/// The bar at the bottom: who's typing, what you're replying to, and the message field.
struct ChatInputBar: View {
    @Binding var draft: String
    @Binding var replyingTo: ChatMessage?
    let typingNames: [String]
    var focused: FocusState<Bool>.Binding
    let onTyping: () -> Void
    let onSend: () -> Void

    private var canSend: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            if !typingNames.isEmpty {
                Text(typingText)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                    .transition(.opacity)
            }
            if let replyingTo {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 1.5).fill(Theme.accent).frame(width: 3, height: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Replying to \(replyingTo.author?.nickname ?? "message")")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.accent)
                        Text(replyingTo.content ?? "[Image]")
                            .font(.caption)
                            .lineLimit(1)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    Spacer()
                    Button { withAnimation(.snappy) { self.replyingTo = nil } } label: {
                        Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.white.opacity(0.5))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            HStack(alignment: .bottom, spacing: 10) {
                TextField("Message", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .focused(focused)
                    .font(.system(size: 16))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .onChange(of: draft) { _, new in if !new.isEmpty { onTyping() } }

                Button(action: onSend) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 17, weight: .bold))
                        .frame(width: 38, height: 38)
                        .background(canSend ? Theme.ownBubble : .white.opacity(0.12), in: Circle())
                        .foregroundStyle(canSend ? .white : .white.opacity(0.4))
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .animation(.snappy(duration: 0.2), value: canSend)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(.ultraThinMaterial)
        .animation(.snappy, value: typingNames)
        .animation(.snappy, value: replyingTo?.messageId)
    }

    private var typingText: String {
        switch typingNames.count {
        case 1: "\(typingNames[0]) is typing…"
        case 2: "\(typingNames[0]) and \(typingNames[1]) are typing…"
        default: "Several people are typing…"
        }
    }
}
