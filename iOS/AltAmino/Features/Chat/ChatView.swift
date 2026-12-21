import AltAminoCore
import AltAminoLive
import ImageIO
import PhotosUI
import SwiftUI

/// An open chat: the chat's background, its messages, and the message bar.
struct ChatView: View {
    @Environment(AminoSession.self) private var session
    @Environment(LiveCenter.self) private var live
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
            live.chatAppeared(route.threadId)
        }
        .onDisappear {
            room?.isVisible = false
            live.chatDisappeared(route.threadId)
        }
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
    @Environment(LiveCenter.self) private var live
    let room: ChatRoom
    let fallbackThread: ChatThread?

    @State private var draft = ""
    @State private var replyingTo: ChatMessage?
    /// Your message being edited in the bar, and what the bar held before.
    @State private var editing: ChatMessage?
    @State private var draftBeforeEdit = ""
    @State private var editError: String?
    /// Names picked from the @ list, to their uids.
    @State private var mentionPicks: [String: String] = [:]
    @State private var atBottom = true
    @State private var sentCount = 0
    /// Messages that arrived while scrolled up.
    @State private var unseen = 0
    @State private var highlighted: String?
    @State private var search: ChatSearch?
    @State private var viewingPack: StickerPackRoute?
    /// A short note at the top ("Added to My Stickers").
    @State private var toast: String?
    /// Hidden until the first page is scrolled to the newest message, so it never flashes the top.
    @State private var positioned = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.navigator) private var navigator
    @State private var settings: ChatSettings?
    @State private var stickers: StickerLibrary?
    /// Someone in the voice chat whose card is open.
    @State private var livePerson: LiveMember?
    @FocusState private var inputFocused: Bool

    private var thread: ChatThread? { room.thread ?? fallbackThread }
    private var chatDraftKey: String { Drafts.chat(ndcId: room.ndcId, threadId: room.threadId) }
    private var isGroup: Bool { thread.map { $0.kind != .privateChat } ?? true }

    var body: some View {
        let rows = ChatLayout.rows(room.entries, me: session.uid, isGroup: isGroup)
        ScrollViewReader { proxy in
            Group {
            // The list is only built once there are messages, so it starts at the newest one
            // instead of being laid out empty and scrolled down afterwards.
            if room.entries.isEmpty {
                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    if room.hasOlder {
                        ProgressView()
                            .tint(.white)
                            .padding(.vertical, 12)
                            .onAppear {
                                // iOS 17 has no scroll geometry: the spinner coming into view is the cue.
                                if #unavailable(iOS 18) { loadOlderOnIOS17(proxy, firstRow: rows.first?.id) }
                            }
                    }
                    ForEach(rows) { row in
                        rowView(row).id(row.id)
                    }
                    Color.clear.frame(height: 6)
                        .id("bottom")
                        .onAppear { atBottom = true; unseen = 0 }
                        .onDisappear { atBottom = false }
                }
                .scrollTargetLayout() // lets the older-page loader know which message is on top
            }
            // Pins the newest message to the bottom, also while older ones are added above.
            .defaultScrollAnchor(.bottom)
            .loadsOlderPages(enabled: positioned && room.hasOlder, isLoading: room.isLoadingOlder) {
                DebugLog.log("chat", "scrolled to top: loading older")
                return await room.loadOlder()
            }
            .pullUpToRefresh {
                DebugLog.log("chat", "pulled up: refreshing newest")
                await room.load()
            }
            .scrollDismissesKeyboard(.interactively)
            .opacity(positioned ? 1 : 0)
            .onAppear { positionAtBottom(proxy) }
            }
            }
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
                guard atBottom || room.entries.last?.message.uid == session.uid else {
                    unseen += 1
                    return
                }
                withAnimation(.snappy) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .overlay(alignment: .bottomTrailing) {
                if !atBottom && positioned {
                    Button {
                        DebugLog.log("chat", "jump to newest (unseen \(unseen))")
                        scrollToNewest(proxy)
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 16, weight: .bold))
                            .frame(width: 40, height: 40)
                            .background(.ultraThinMaterial, in: Circle())
                            .overlay(alignment: .topTrailing) {
                                if unseen > 0 {
                                    Text("\(min(unseen, 99))")
                                        .font(.system(size: 11, weight: .bold))
                                        .frame(minWidth: 18, minHeight: 18)
                                        .background(Theme.unreadRed, in: Capsule())
                                        .offset(x: 4, y: -4)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .padding(14)
                    .transition(.scale.combined(with: .opacity))
                    .accessibilityLabel("Jump to newest")
                }
            }
            .animation(.snappy, value: atBottom)
            .onChange(of: highlighted) { _, id in
                guard let id else { return }
                withAnimation(.snappy) { proxy.scrollTo(id, anchor: .center) }
                // A search keeps its match lit; a jump to a quoted message fades.
                if search == nil { Task { try? await Task.sleep(for: .seconds(1.2)); withAnimation { if search == nil { highlighted = nil } } } }
            }
            .safeAreaInset(edge: .top, spacing: 0) { topBar }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if room.thread?.isMember == false {
                    JoinChatBar(room: room, isLive: room.live.isLive || live.isIn(threadId: room.threadId))
                } else {
                ChatInputBar(
                    draft: $draft,
                    replyingTo: $replyingTo,
                    editing: editing,
                    mentionPicks: $mentionPicks,
                    members: room.members,
                    onNeedMembers: { Task { await room.loadMembers() } },
                    onCancelEdit: endEditing,
                    typingNames: room.typingUsers.map(\.nickname),
                    focused: $inputFocused,
                    stickers: stickers ?? StickerLibrary(session: session, ndcId: room.ndcId),
                    onTyping: { room.userIsTyping() },
                    onSendText: send,
                    onSend: send,
                    onNotice: { toast = $0 },
                    liveRoom: room.live.isLive || live.isIn(threadId: room.threadId) ? room : nil
                )
                }
            }
        }
        // A live chat plays as soon as it's open: you're in its audience, as in Amino.
        .task(id: room.live.isLive && room.thread != nil && live.chatsOnScreen.contains(room.threadId)) {
            guard room.live.isLive, let thread = room.thread else { return }
            await live.listen(thread)
        }
        .task {
            if draft.isEmpty, let saved = Drafts.load(chatDraftKey) { draft = saved.text }
            if stickers == nil { stickers = StickerLibrary(session: session, ndcId: room.ndcId) }
            if room.state == .idle { await room.load() }
            // Knows about My Stickers before the first long-press.
            await stickers?.load()
        }
        // A half-written message is still there when you come back.
        .task(id: draft) {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, editing == nil else { return }
            Drafts.save(Draft(text: draft), key: chatDraftKey)
        }
        .toast($toast, topPadding: 58)
        .alert("Couldn't edit", isPresented: Binding(get: { editError != nil }, set: { if !$0 { editError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(editError ?? "") }
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: search?.current) { _, id in highlighted = id }
        .sheet(item: $viewingPack) { route in
            StickerPackSheet(collectionId: route.collectionId, library: stickers ?? StickerLibrary(session: session, ndcId: room.ndcId))
        }
        .onChange(of: room.entries.last?.id) { _, _ in search?.refresh(keepPosition: true) }
        .onChange(of: settings?.hasLeft) { _, left in
            // Leaving closes the settings and the chat together.
            if left == true { settings = nil; navigator.pop(2) }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: sentCount)
        .overlay { LiveMemberCardHost(room: room, member: $livePerson) }
    }

    /// Makes sure the list sits on the newest message, then reveals it.
    private func positionAtBottom(_ proxy: ScrollViewProxy) {
        guard !positioned else { return }
        Task { @MainActor in
            proxy.scrollTo("bottom", anchor: .bottom)
            // Lazy rows settle their heights over a frame or two; land again once they have.
            try? await Task.sleep(for: .milliseconds(80))
            proxy.scrollTo("bottom", anchor: .bottom)
            DebugLog.log("chat", "opened at newest, \(room.entries.count) messages")
            withAnimation(.easeOut(duration: 0.15)) { positioned = true }
        }
    }

    /// iOS 17: one page when the spinner at the top comes into view, then the previously oldest
    /// message is put back at the top so the view doesn't jump to the new page.
    private func loadOlderOnIOS17(_ proxy: ScrollViewProxy, firstRow: String?) {
        guard positioned, !atBottom, room.hasOlder, !room.isLoadingOlder else { return }
        Task {
            guard let added = await room.loadOlder(), added > 0, let firstRow else { return }
            try? await Task.sleep(for: .milliseconds(50)) // let the new rows lay out first
            proxy.scrollTo(firstRow, anchor: .top)
        }
    }

    /// Animated jumps across lazy rows can land short of the end, so it lands again afterwards.
    private func scrollToNewest(_ proxy: ScrollViewProxy) {
        withAnimation(.snappy) { proxy.scrollTo("bottom", anchor: .bottom) }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            proxy.scrollTo("bottom", anchor: .bottom)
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
                isHighlighted: highlighted == model.id,
                onQuoteTap: { messageId in
                    if let entry = room.entries.first(where: { $0.message.messageId == messageId }) { highlighted = entry.id }
                },
                onRetry: { Task { await room.retry(model.entry) } },
                onDiscard: { room.discard(model.entry) },
                onReply: {
                    replyingTo = model.message
                    inputFocused = true
                },
                onReact: { emoji in Task { await room.toggleReaction(emoji, on: model.entry) } },
                onDelete: { Task { try? await room.delete(model.entry) } },
                onEdit: model.isMine && model.entry.delivery == .sent && model.message.isEditableText
                    ? { startEditing(model.message) } : nil,
                onViewStickerPack: {
                    DebugLog.log("chat", "sticker pack \($0)")
                    viewingPack = StickerPackRoute(collectionId: $0)
                },
                onSaveSticker: stickers?.myStickers != nil ? { url, name in saveSticker(url, name: name) } : nil
            )
        }
    }


    private func saveSticker(_ url: URL, name: String?) {
        guard let stickers else { return }
        if stickers.isInMyStickers(url) { toast = "Already in My Stickers"; return }
        Task {
            do {
                try await stickers.saveToMyStickers(url, name: name)
                toast = "Added to My Stickers"
            } catch {
                toast = StickerError.saving(error)
            }
        }
    }

    private func send(_ content: OutgoingContent) {
        let reply = replyingTo
        replyingTo = nil
        sentCount += 1
        Task { await room.send(content, replyTo: reply) }
    }

    private func send() {
        if let editing {
            let text = draft
            guard let entry = room.entries.first(where: { $0.message.messageId == editing.messageId }) else { return endEditing() }
            endEditing()
            Task {
                do { try await room.edit(entry, to: text) } catch { editError = AminoError.wrap(error).message }
            }
            return
        }
        let text = draft
        let reply = replyingTo
        let mentions = Mention.uids(in: text, picked: mentionPicks)
        draft = ""
        replyingTo = nil
        mentionPicks = [:]
        sentCount += 1
        Task { await room.send(text, replyTo: reply, mentions: mentions) }
    }

    @ViewBuilder private var topBar: some View {
        if let search {
            ChatSearchBar(search: search, onDone: endSearch)
                .transition(.move(edge: .top).combined(with: .opacity))
        } else {
            let canSearch = room.state == .loaded
            let hasThread = room.thread != nil
            let isLive = room.live.isLive || live.isIn(threadId: room.threadId)
            VStack(spacing: 0) {
                ChatHeader(title: title,
                           isLive: isLive,
                           onBack: { dismiss() },
                           onSearch: canSearch ? { startSearch() } : nil,
                           onSettings: hasThread ? { openSettings() } : nil,
                           onClose: { dismiss() })
                if isLive {
                    // Amino's stage: host, everyone in the voice chat, and the seats. The seats
                    // fold away while you type so the keyboard leaves room for the messages.
                    Group {
                        if room.live.kind == .screening {
                            ScreeningStage(room: room, thread: thread, isCompact: inputFocused) { livePerson = $0 }
                        } else {
                            LiveStageView(room: room, thread: thread, showsSeats: !inputFocused) { livePerson = $0 }
                        }
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            // One solid backing for the header and the stage, so messages scrolling under them
            // don't show through.
            .background { ChatChromeBackground().ignoresSafeArea(edges: .top) }
            // GO LIVE hangs under the title, over the messages, like Amino's.
            .overlay(alignment: .bottomLeading) {
                GoLivePill(room: room, thread: thread)
                    .alignmentGuide(.bottom) { $0[.top] }
            }
            // So does the voice chat's connecting status.
            .overlay(alignment: .bottom) {
                LiveConnectionPill(threadId: room.threadId)
                    .alignmentGuide(.bottom) { $0[.top] }
            }
            .animation(.snappy, value: isLive)
            .animation(.snappy, value: inputFocused)
        }
    }

    private func openSettings() {
        let screen = ChatSettings(session: session, room: room)
        settings = screen
        navigator.push(screen)
    }

    private func startSearch() {
        inputFocused = false
        withAnimation(.snappy) { search = ChatSearch(room: room) }
    }

    private func endSearch() {
        withAnimation(.snappy) { search = nil; highlighted = nil }
    }

    private func startEditing(_ message: ChatMessage) {
        if editing == nil { draftBeforeEdit = draft }
        replyingTo = nil
        withAnimation(.snappy) { editing = message }
        draft = message.content ?? ""
        inputFocused = true
    }

    private func endEditing() {
        withAnimation(.snappy) { editing = nil }
        draft = draftBeforeEdit
        draftBeforeEdit = ""
    }

}

/// Shown instead of the message bar in a public chat you haven't joined. While the chat is live,
/// the voice chat buttons sit beside it: you can listen without joining the chat.
struct JoinChatBar: View {
    let room: ChatRoom
    var isLive = false
    @State private var isJoining = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 6) {
            if let error {
                Text(error).font(.caption).foregroundStyle(Theme.unreadRed)
            }
            HStack(spacing: 8) {
                if isLive {
                    LiveBarControls(room: room)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                joinButton
            }
            .animation(.snappy, value: isLive)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    private var joinButton: some View {
        Button {
            isJoining = true
            Task {
                do { try await room.join(); error = nil } catch { self.error = AminoError.wrap(error).message }
                isJoining = false
            }
        } label: {
            ZStack {
                Text("Join Chat").font(.system(size: 16, weight: .heavy)).opacity(isJoining ? 0 : 1)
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

/// Amino's chat header: back, the chat's name (and member count), search and settings, and the
/// ✕ in the top right corner that closes the chat, where Amino users' thumbs expect it.
struct ChatHeader: View {
    let title: String
    var isLive = false
    let onBack: () -> Void
    var onSearch: (() -> Void)?
    var onSettings: (() -> Void)?
    var onClose: (() -> Void)?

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

            HStack(spacing: 6) {
                if isLive { LiveBadge() }
                Text(title)
                    .font(.system(size: 19, weight: .heavy))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let onSearch {
                Button(action: onSearch) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 40, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Search in chat")
            }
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
            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 19, weight: .bold))
                        .frame(width: 40, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close chat")
            }
        }
        .foregroundStyle(.white)
        .readableOnImages()
        .padding(.leading, 4)
        .padding(.trailing, 6)
        .frame(height: 50)
    }
}

/// Behind the chat's header (and the voice chat stage under it): frosted, and dark enough that
/// the messages scrolling beneath don't read through.
struct ChatChromeBackground: View {
    var body: some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            .overlay(Color.black.opacity(0.45))
    }
}

/// The bar at the bottom: who's typing, what you're replying to, and the message field with its
/// photo, sticker and voice buttons.
struct ChatInputBar: View {
    @Binding var draft: String
    @Binding var replyingTo: ChatMessage?
    let editing: ChatMessage?
    @Binding var mentionPicks: [String: String]
    let members: [UserProfile]
    let onNeedMembers: () -> Void
    let onCancelEdit: () -> Void
    let typingNames: [String]
    var focused: FocusState<Bool>.Binding
    let stickers: StickerLibrary
    let onTyping: () -> Void
    let onSendText: () -> Void
    let onSend: (OutgoingContent) -> Void
    var onNotice: (String) -> Void = { _ in }
    /// The chat, while it has a voice chat: its buttons join the bar and replace voice notes.
    var liveRoom: ChatRoom? = nil

    @State private var photoItem: PhotosPickerItem?
    @State private var showStickers = false
    @State private var recorder = VoiceRecorder()
    @State private var isPreparingPhoto = false
    @State private var micDenied = false
    @State private var micBusy = false

    private var canSend: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        bar.onDisappear {
            // Leaving the chat mid-recording throws the note away and frees the mic.
            if recorder.state == .recording { recorder.cancel() }
        }
    }

    private var bar: some View {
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
            if let query = mentionQuery, !mentionMatches(query).isEmpty {
                MentionSuggestions(people: mentionMatches(query), pick: pickMention)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if let editing {
                editBanner(editing)
            } else if let replyingTo {
                replyBanner(replyingTo)
            }
            if recorder.state == .recording {
                recordingBar
            } else {
                composeBar
            }
            if showStickers {
                StickerPanel(library: stickers, onPick: { onSend(.sticker($0)) }, onNotice: onNotice)
                .frame(height: 260)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        // Reaches down behind the keyboard too: iOS's floating keyboard has rounded corners,
        // and the chat showed through them.
        .background { Rectangle().fill(.ultraThinMaterial).ignoresSafeArea(.all, edges: .bottom) }
        .animation(.snappy, value: typingNames)
        .animation(.snappy, value: replyingTo?.messageId)
        .animation(.snappy, value: mentionQuery)
        .onChange(of: mentionQuery != nil) { _, typing in if typing { onNeedMembers() } }
        .animation(.snappy, value: showStickers)
        .animation(.snappy, value: recorder.state)
        .onChange(of: focused.wrappedValue) { _, isFocused in if isFocused { showStickers = false } }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            Task { await sendPhoto(item) }
        }
        .alert("Microphone access is off", isPresented: $micDenied) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Allow AltAmino to use the microphone in Settings to send voice notes.")
        }
        .alert("You're in a voice chat", isPresented: $micBusy) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Leave the voice chat to record a voice note.")
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: recorder.state)
    }

    private var composeBar: some View {
        let preparing = isPreparingPhoto
        return HStack(alignment: .bottom, spacing: 8) {
            PhotosPicker(selection: $photoItem, matching: .images, photoLibrary: .shared()) {
                ZStack {
                    Image(systemName: "plus").opacity(preparing ? 0 : 1)
                    if preparing { ProgressView().controlSize(.small).tint(.white) }
                }
                .font(.system(size: 20, weight: .semibold))
                .frame(width: 36, height: 38)
            }
            .buttonStyle(.plain)
            .disabled(isPreparingPhoto)
            .accessibilityLabel("Send a photo")

            HStack(alignment: .bottom, spacing: 4) {
                TextField("Message", text: $draft, axis: .vertical)
                    .lineLimit(1...5)
                    .focused(focused)
                    .font(.system(size: 16))
                    .padding(.leading, 14)
                    .padding(.vertical, 9)
                    .onChange(of: draft) { _, new in if !new.isEmpty { onTyping() } }
                Button {
                    if showStickers {
                        showStickers = false
                        focused.wrappedValue = true
                    } else {
                        focused.wrappedValue = false
                        showStickers = true
                        Task { await stickers.load() }
                    }
                } label: {
                    Image(systemName: showStickers ? "keyboard" : "face.smiling")
                        .font(.system(size: 20))
                        .frame(width: 34, height: 38)
                        .foregroundStyle(.white.opacity(0.75))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showStickers ? "Keyboard" : "Stickers")
            }
            .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 20, style: .continuous))

            if let liveRoom, !canSend {
                LiveBarControls(room: liveRoom)
                    .transition(.scale.combined(with: .opacity))
            }

            if canSend {
                Button(action: onSendText) {
                    Image(systemName: editing == nil ? "arrow.up" : "checkmark")
                        .font(.system(size: 17, weight: .bold))
                        .frame(width: 38, height: 38)
                        .background(Theme.ownBubble, in: Circle())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .transition(.scale.combined(with: .opacity))
                .accessibilityLabel(editing == nil ? "Send" : "Save Edit")
            } else if liveRoom == nil {
                Button {
                    showStickers = false
                    Task {
                        await recorder.start()
                        if recorder.state == .denied { micDenied = true }
                        if recorder.state == .busy { micBusy = true }
                    }
                } label: {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .frame(width: 38, height: 38)
                        .background(.white.opacity(0.12), in: Circle())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .transition(.scale.combined(with: .opacity))
                .accessibilityLabel("Record a voice note")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .animation(.snappy(duration: 0.2), value: canSend)
    }

    private var recordingBar: some View {
        HStack(spacing: 12) {
            Button { recorder.cancel() } label: {
                Image(systemName: "trash")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 38, height: 38)
                    .foregroundStyle(Theme.unreadRed)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Discard recording")

            HStack(spacing: 8) {
                Circle().fill(Theme.unreadRed).frame(width: 8, height: 8)
                    .opacity(Int(recorder.elapsed * 2) % 2 == 0 ? 1 : 0.3)
                Text(VoiceNoteBubble.format(recorder.elapsed))
                    .font(.system(size: 15, weight: .semibold).monospacedDigit())
                LiveLevels(levels: recorder.levels).frame(height: 24)
            }
            .padding(.horizontal, 14)
            .frame(height: 40)
            .background(.white.opacity(0.12), in: Capsule())

            Button {
                if let (data, duration) = recorder.finish() { onSend(.voice(data, duration: duration)) }
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 17, weight: .bold))
                    .frame(width: 38, height: 38)
                    .background(Theme.ownBubble, in: Circle())
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Send voice note")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .transition(.opacity)
    }

    // MARK: Mentions

    /// What follows an "@" being typed at the end of the message, if one is.
    private var mentionQuery: String? {
        guard let at = draft.lastIndex(of: "@") else { return nil }
        if at > draft.startIndex {
            let before = draft[draft.index(before: at)]
            guard before.isWhitespace else { return nil } // an email address, or a picked mention
        }
        let query = draft[draft.index(after: at)...]
        guard query.count <= 24, !query.contains(where: \.isNewline), query.filter(\.isWhitespace).count <= 1 else { return nil }
        return String(query)
    }

    private func mentionMatches(_ query: String) -> [UserProfile] {
        let named = members.filter { !$0.nickname.isEmpty }
        let matches = query.isEmpty ? named : named.filter { $0.nickname.localizedCaseInsensitiveContains(query) }
        return Array(matches.prefix(5))
    }

    private func pickMention(_ person: UserProfile) {
        guard let at = draft.lastIndex(of: "@") else { return }
        draft = String(draft[..<at]) + Mention.tag(person.nickname) + " "
        mentionPicks[person.nickname] = person.uid
    }

    private func editBanner(_ message: ChatMessage) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "pencil").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.accent).frame(width: 3)
                .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 1) {
                Text("Editing message")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.accent)
                Text(AltMark.plain(message.content ?? ""))
                    .font(.caption)
                    .lineLimit(1)
                    .foregroundStyle(.white.opacity(0.7))
            }
            Spacer()
            Button(action: onCancelEdit) {
                Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.white.opacity(0.5))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel Edit")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func replyBanner(_ message: ChatMessage) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 1.5).fill(Theme.accent).frame(width: 3, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text("Replying to \(message.author?.nickname ?? "message")")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.accent)
                Text(message.content.map(AltMark.plain) ?? (message.isVoiceNote ? "Voice note" : message.stickerURL != nil ? "Sticker" : "Photo"))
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

    @MainActor private func sendPhoto(_ item: PhotosPickerItem) async {
        isPreparingPhoto = true
        defer { isPreparingPhoto = false }
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        let jpeg = await Task.detached(priority: .userInitiated) { PhotoEncoder.jpeg(from: data) }.value
        if let jpeg { onSend(.image(jpeg)) }
    }

    private var typingText: String {
        switch typingNames.count {
        case 1: "\(typingNames[0]) is typing…"
        case 2: "\(typingNames[0]) and \(typingNames[1]) are typing…"
        default: "Several people are typing…"
        }
    }
}

/// Shrinks a picked photo to a sensible size for chat and encodes it as JPEG.
enum PhotoEncoder {
    static func jpeg(from data: Data, maxPixel: CGFloat = 2048, quality: CGFloat = 0.82) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cg).jpegData(compressionQuality: quality)
    }
}

/// The people matching an "@" being typed, above the message bar.
private struct MentionSuggestions: View {
    let people: [UserProfile]
    let pick: (UserProfile) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(people, id: \.uid) { person in
                Button { pick(person) } label: {
                    HStack(spacing: 10) {
                        Avatar(url: person.icon, size: 30)
                        Text(person.nickname)
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Takes the header's place while searching: the field, where you are in the matches, and
/// arrows to step through them (up is older, like scrolling up).
private struct ChatSearchBar: View {
    @Bindable var search: ChatSearch
    let onDone: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.6))
                    TextField("Search this chat", text: $search.query)
                        .focused($focused)
                        .submitLabel(.search)
                        .autocorrectionDisabled()
                        .onSubmit { search.older() }
                    if !search.query.isEmpty {
                        Text(search.matches.isEmpty ? "0" : "\(search.position + 1) of \(search.matches.count)")
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 36)
                .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                Button { search.older() } label: { Image(systemName: "chevron.up").frame(width: 30, height: 36) }
                    .disabled(search.position + 1 >= search.matches.count)
                    .accessibilityLabel("Older match")
                Button { search.newer() } label: { Image(systemName: "chevron.down").frame(width: 30, height: 36) }
                    .disabled(search.position == 0)
                    .accessibilityLabel("Newer match")
                Button("Done", action: onDone).font(.system(size: 16, weight: .semibold))
            }
            .font(.system(size: 16, weight: .bold))
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
            .frame(height: 50)

            if search.canSearchOlder && (search.matches.isEmpty || search.position + 1 == search.matches.count) {
                Button {
                    Task { await search.searchOlder() }
                } label: {
                    HStack(spacing: 6) {
                        if search.isSearchingOlder { ProgressView().controlSize(.small).tint(.white) }
                        Text(search.isSearchingOlder ? "Looking further back…"
                             : search.matches.isEmpty ? "No matches loaded. Search older messages" : "Search older messages")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .padding(.bottom, 8)
                }
                .buttonStyle(.plain)
                .disabled(search.isSearchingOlder)
            }
        }
        .foregroundStyle(.white)
        .background { ChatChromeBackground().ignoresSafeArea(edges: .top) }
        .onAppear { focused = true }
    }
}

private extension View {
    /// Older pages as you scroll up; see OlderPages. iOS 17 uses the spinner's onAppear instead.
    @ViewBuilder func loadsOlderPages(enabled: Bool, isLoading: Bool, load: @escaping @MainActor () async -> Int?) -> some View {
        if #available(iOS 18, *) {
            modifier(OlderPages(enabled: enabled, isLoading: isLoading, load: load))
        } else {
            self
        }
    }
}

/// Loads older messages while you're near the top, and keeps what you're reading in place.
///
/// Measured on UIKit (Mac Catalyst probes): a bottom-anchored ScrollView does not hold its place
/// when rows are inserted above, not even with defaultScrollAnchor(.bottom, for: .sizeChanges).
/// It stays at the same offset and shows the new page, which is what kept loading forever, or
/// left the spinner stuck. Shifting by the growth in content height isn't reliable either,
/// because a lazy stack's height keeps changing as rows get measured. So it remembers the
/// message at the top of the screen when a load starts and, once the new rows are laid out,
/// puts that message back at the top. Doing it in the same update as the insert doesn't work,
/// because the rows aren't laid out yet. The list needs .scrollTargetLayout() for the top row
/// to be known.
///
/// A page loads only when you're scrolling yourself (never on open), you're within about a screen
/// of the top, there is more history and nothing is loading. Each page needs a movement of yours,
/// so a page can never set off the next one, even if putting you back in place fails.
@available(iOS 18, *)
private struct OlderPages: ViewModifier {
    let enabled: Bool
    let isLoading: Bool
    let load: @MainActor () async -> Int?

    private struct Metrics: Equatable {
        /// Distance from the top of the content to the top of the visible area.
        var fromTop: CGFloat
        var contentHeight: CGFloat
        var viewport: CGFloat
    }

    @State private var metrics = Metrics(fromTop: .infinity, contentHeight: 0, viewport: 0)
    /// You've moved the list since the last page (a drag, or the glide after one).
    @State private var userScrolled = false
    @State private var working = false
    /// The message at the top of the screen right now.
    @State private var topRow: String?
    /// The message to put back at the top once a loaded page is laid out.
    @State private var restoreTo: String?

    private var nearTop: Bool { metrics.fromTop < metrics.viewport * 0.75 }
    private var shouldLoad: Bool { enabled && userScrolled && nearTop && !isLoading && !working }

    func body(content: Content) -> some View {
        // ScrollPosition.scrollTo(id:anchor: .top) lands a screen off in a bottom-anchored list
        // (probed); the reader's scrollTo lands where asked.
        ScrollViewReader { proxy in
            tracked(content, proxy: proxy)
        }
    }

    private func tracked(_ content: Content, proxy: ScrollViewProxy) -> some View {
        content
            .onScrollPhaseChange { _, phase in
                if phase == .interacting || phase == .decelerating { userScrolled = true }
            }
            .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.01) { visible in
                topRow = visible.first
            }
            .onScrollGeometryChange(for: Metrics.self) { geometry in
                Metrics(fromTop: geometry.contentOffset.y + geometry.contentInsets.top,
                        contentHeight: geometry.contentSize.height,
                        viewport: geometry.containerSize.height)
            } action: { _, new in
                metrics = new
                // The first layout after the page went in: the rows exist now.
                if let id = restoreTo, new.contentHeight > 0 { restore(id, proxy: proxy) }
            }
            .onChange(of: shouldLoad) { _, should in
                if should { start(proxy: proxy) }
            }
    }

    private func start(proxy: ScrollViewProxy) {
        working = true
        userScrolled = false
        let topRow = topRow
        Task {
            let added = await load()
            if let added, added > 0, let topRow {
                restoreTo = topRow
                // In case no layout change reports back (it normally does within a frame).
                try? await Task.sleep(for: .milliseconds(80))
                if let id = restoreTo { restore(id, proxy: proxy) }
            } else {
                working = false
            }
        }
    }

    /// Jumps among rows that aren't measured yet land short, so it lands again once they are
    /// (unless you've started scrolling in the meantime).
    private func restore(_ id: String, proxy: ScrollViewProxy) {
        restoreTo = nil
        proxy.scrollTo(id, anchor: .top)
        Task {
            try? await Task.sleep(for: .milliseconds(120))
            if !userScrolled { proxy.scrollTo(id, anchor: .top) }
            working = false
        }
    }
}
