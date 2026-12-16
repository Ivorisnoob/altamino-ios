import AltAminoCore
import ImageIO
import PhotosUI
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
    /// Messages that arrived while scrolled up.
    @State private var unseen = 0
    @State private var highlighted: String?
    /// Hidden until the first page is scrolled to the newest message, so it never flashes the top.
    @State private var positioned = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.navigator) private var navigator
    @State private var settings: ChatSettings?
    @State private var stickers: StickerLibrary?
    @FocusState private var inputFocused: Bool

    private var thread: ChatThread? { room.thread ?? fallbackThread }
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
                            // Older messages load only after you scroll up to them yourself, never on open.
                            .task(id: positioned && !atBottom ? room.entries.count : -1) {
                                guard positioned, !atBottom else { return }
                                DebugLog.log("chat", "scrolled to top: loading older")
                                await room.loadOlder()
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
            }
            // Pins the newest message to the bottom, also while older ones are added above.
            .defaultScrollAnchor(.bottom)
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
                Task { try? await Task.sleep(for: .seconds(1.2)); withAnimation { highlighted = nil } }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                ChatHeader(title: title, onBack: { dismiss() }, onSettings: room.thread == nil ? nil : {
                    let screen = ChatSettings(session: session, room: room)
                    settings = screen
                    navigator.push(screen)
                })
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if room.thread?.isMember == false {
                    JoinChatBar(room: room)
                } else {
                ChatInputBar(
                    draft: $draft,
                    replyingTo: $replyingTo,
                    typingNames: room.typingUsers.map(\.nickname),
                    focused: $inputFocused,
                    stickers: stickers ?? StickerLibrary(session: session, ndcId: room.ndcId),
                    onTyping: { room.userIsTyping() },
                    onSendText: send,
                    onSend: send
                )
                }
            }
        }
        .task {
            if stickers == nil { stickers = StickerLibrary(session: session, ndcId: room.ndcId) }
            if room.state == .idle { await room.load() }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: settings?.hasLeft) { _, left in
            // Leaving closes the settings and the chat together.
            if left == true { settings = nil; navigator.pop(2) }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: sentCount)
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
                onDelete: { Task { try? await room.delete(model.entry) } }
            )
        }
    }


    private func send(_ content: OutgoingContent) {
        let reply = replyingTo
        replyingTo = nil
        sentCount += 1
        Task { await room.send(content, replyTo: reply) }
    }

    private func send() {
        let text = draft
        let reply = replyingTo
        draft = ""
        replyingTo = nil
        sentCount += 1
        Task { await room.send(text, replyTo: reply) }
    }

}

/// Shown instead of the message bar in a public chat you haven't joined.
struct JoinChatBar: View {
    let room: ChatRoom
    @State private var isJoining = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 6) {
            if let error {
                Text(error).font(.caption).foregroundStyle(Theme.unreadRed)
            }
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
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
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

/// The bar at the bottom: who's typing, what you're replying to, and the message field with its
/// photo, sticker and voice buttons.
struct ChatInputBar: View {
    @Binding var draft: String
    @Binding var replyingTo: ChatMessage?
    let typingNames: [String]
    var focused: FocusState<Bool>.Binding
    let stickers: StickerLibrary
    let onTyping: () -> Void
    let onSendText: () -> Void
    let onSend: (OutgoingContent) -> Void

    @State private var photoItem: PhotosPickerItem?
    @State private var showStickers = false
    @State private var recorder = VoiceRecorder()
    @State private var isPreparingPhoto = false
    @State private var micDenied = false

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
            if let replyingTo {
                replyBanner(replyingTo)
            }
            if recorder.state == .recording {
                recordingBar
            } else {
                composeBar
            }
            if showStickers {
                StickerPanel(library: stickers) { sticker in
                    onSend(.sticker(sticker))
                }
                .frame(height: 260)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        // Reaches down behind the keyboard too: iOS's floating keyboard has rounded corners,
        // and the chat showed through them.
        .background { Rectangle().fill(.ultraThinMaterial).ignoresSafeArea(.all, edges: .bottom) }
        .animation(.snappy, value: typingNames)
        .animation(.snappy, value: replyingTo?.messageId)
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

            if canSend {
                Button(action: onSendText) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 17, weight: .bold))
                        .frame(width: 38, height: 38)
                        .background(Theme.ownBubble, in: Circle())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .transition(.scale.combined(with: .opacity))
                .accessibilityLabel("Send")
            } else {
                Button {
                    showStickers = false
                    Task {
                        await recorder.start()
                        if recorder.state == .denied { micDenied = true }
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
