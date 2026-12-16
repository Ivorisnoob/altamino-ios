import AminoKit
import Foundation
import Observation

/// One open chat: its history, live messages, sending, read receipts and typing.
///
/// Messages are kept oldest first. Messages being sent sit at the bottom until the server's copy
/// arrives (from the send call or the websocket, whichever is first) and replaces them in place.
@MainActor
@Observable
public final class ChatRoom {
    public struct Entry: Identifiable, Hashable, Sendable {
        public var message: ChatMessage
        public var delivery: Delivery
        /// Stable across the pending → sent swap, so lists don't re-create the row.
        public let id: String
    }

    public enum Delivery: Hashable, Sendable {
        case sent
        case sending
        case failed(String)
    }

    public let ndcId: Int
    public let threadId: String
    public internal(set) var thread: ChatThread?
    public private(set) var entries: [Entry] = []
    public private(set) var state: LoadState = .idle
    /// False until the first fresh page says there is more.
    public private(set) var hasOlder = false
    public private(set) var isLoadingOlder = false
    /// Other people typing right now.
    public private(set) var typingUsers: [UserProfile] = []
    /// Who's in the chat, for @mentions; loaded the first time it's needed.
    public private(set) var members: [UserProfile] = []
    private var membersLoaded = false

    /// Set while the chat is on screen: marks messages read, shows who's typing and follows the
    /// chat's live session.
    public var isVisible = false {
        didSet {
            guard isVisible != oldValue else { return }
            if isVisible { scheduleMarkRead() }
            Task { await session.realtime.watchTyping(isVisible, ndcId: ndcId, threadId: threadId) }
            followLive(isVisible)
        }
    }

    /// What's live in this chat.
    public var live: LiveBoard.Status { session.lives.status(threadId: threadId) }

    @ObservationIgnored private let session: AminoSession
    @ObservationIgnored private var subscription: EventSubscription?
    @ObservationIgnored private var olderPageToken: String?
    /// The user as they appear in this community (nickname and avatar differ per community).
    @ObservationIgnored private var myProfile: UserProfile?
    @ObservationIgnored private var knownIds: Set<String> = []
    @ObservationIgnored private var lastMarkedRead: String?
    @ObservationIgnored private var markReadTask: Task<Void, Never>?
    @ObservationIgnored private var typingStopTask: Task<Void, Never>?
    @ObservationIgnored private var isTyping = false
    @ObservationIgnored private var hasLoadedFresh = false
    /// What each pending message carries, by clientRefId, for sending and retrying.
    @ObservationIgnored private var outgoing: [Int: (OutgoingContent, String?)] = [:]
    @ObservationIgnored private var typingExpiry: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var reacting: Set<String> = []

    init(session: AminoSession, ndcId: Int, threadId: String, thread: ChatThread?) {
        self.session = session
        self.ndcId = ndcId
        self.threadId = threadId
        self.thread = thread
        subscription = session.subscribe { [weak self] event in self?.handle(event) }
    }

    // MARK: - Loading

    /// Loads the chat and its newest messages. Safe to call again to refresh.
    public func load() async {
        guard !state.isLoading else { return }
        state = .loading
        // Show the chat as it was last time while the network catches up.
        if entries.isEmpty, let cached = await session.client.cachedMessages(ndcId: ndcId, threadId: threadId) {
            for message in cached.messages.reversed() { insert(message) }
            DebugLog.log("chat", "open x\(ndcId) \(threadId.prefix(8)): \(cached.messages.count) cached")
        }
        async let details = try? session.client.chat(ndcId: ndcId, threadId: threadId)
        async let mine: UserProfile? = myProfile == nil ? loadMyProfile() : myProfile
        do {
            let page = try await session.client.messages(ndcId: ndcId, threadId: threadId)
            if !hasLoadedFresh {
                hasLoadedFresh = true
                // The cached page may be stale or far behind: start over from the server's copy,
                // keeping only messages still being sent.
                entries.removeAll { $0.delivery == .sent }
                knownIds.removeAll()
                olderPageToken = page.nextPageToken
                hasOlder = page.nextPageToken != nil
            }
            for message in page.messages.reversed() { insert(message) }
            DebugLog.log("chat", "fresh x\(ndcId) \(threadId.prefix(8)): \(page.messages.count) newest, \(entries.count) shown, hasOlder \(hasOlder)")
            state = .loaded
            scheduleMarkRead()
        } catch is CancellationError {
            state = entries.isEmpty ? .idle : .loaded
        } catch {
            DebugLog.log("chat", "load failed x\(ndcId) \(threadId.prefix(8)): \(error)")
            state = .failed(.wrap(error))
        }
        if let details = await details {
            thread = details
            session.lives.note(CollectionOfOne(details))
        }
        if let mine = await mine { myProfile = mine }
    }

    // MARK: - Live session

    /// Enters the chat on the websocket so its live session (if any) is reported, or leaves it.
    /// Anyone can follow a chat's live session, members or not: public chats can be listened to
    /// before joining them. Leaving would also take you out of the chat's live session, so that
    /// stays entered while you're in it.
    private func followLive(_ follow: Bool) {
        session.lives.follow(follow, threadId: threadId)
        Task {
            if follow {
                await session.realtime.enterThread(ndcId: ndcId, threadId: threadId)
                await refreshLive()
            } else if session.lives.joinedThreadId != threadId {
                await session.realtime.leaveThread(ndcId: ndcId, threadId: threadId)
            }
        }
    }

    /// Organizers: sets who may go on stage in this chat's voice chats.
    public func setStageAccess(_ access: StageAccess) async throws {
        try await session.client.setStageAccess(access, ndcId: ndcId, threadId: threadId)
        guard var fresh = thread else { return }
        fresh.stageAccess = access
        thread = fresh
        session.publish(.threadChanged(fresh))
    }

    /// Hosts and co-hosts: removes someone from the chat, banning them unless `allowRejoin`.
    public func remove(_ uid: String, allowRejoin: Bool) async throws {
        try await session.client.removeChatMember(uid, allowRejoin: allowRejoin, ndcId: ndcId, threadId: threadId)
        members.removeAll { $0.uid == uid }
    }

    /// Rings a chat member into the chat's running voice chat.
    public func inviteToLive(_ uid: String) async throws {
        try await session.client.inviteToLive(uid, ndcId: ndcId, threadId: threadId)
    }

    /// Reports the chat to the community's moderators.
    public func report(_ reason: ReportReason, details: String) async -> Bool {
        (try? await session.client.report(objectId: threadId, objectType: 12, reason: reason, message: details, ndcId: ndcId)) != nil
    }

    /// Asks who's in the chat's live session right now.
    public func refreshLive() async {
        guard let members = try? await session.realtime.liveMembers(ndcId: ndcId, threadId: threadId) else { return }
        session.lives.update(threadId: threadId, members: members, kind: thread?.liveKind)
    }

    private func loadMyProfile() async -> UserProfile? {
        guard let uid = session.uid else { return nil }
        if ndcId == 0 { return session.me }
        return try? await session.client.profile(uid: uid, ndcId: ndcId)
    }

    /// Loads the page before the oldest message shown.
    /// Loads the page before the oldest message shown. Returns how many messages it added, or
    /// nil when it couldn't load.
    @discardableResult
    public func loadOlder() async -> Int? {
        guard hasOlder, !isLoadingOlder, let token = olderPageToken else { return 0 }
        isLoadingOlder = true
        defer { isLoadingOlder = false }
        do {
            let page = try await session.client.messages(ndcId: ndcId, threadId: threadId, before: token)
            olderPageToken = page.nextPageToken
            hasOlder = page.nextPageToken != nil
            let fresh = page.messages.reversed().filter { !knownIds.contains($0.messageId) }
            knownIds.formUnion(fresh.map(\.messageId))
            entries.insert(contentsOf: fresh.map { Entry(message: $0, delivery: .sent, id: $0.messageId) }, at: 0)
            DebugLog.log("chat", "older \(threadId.prefix(8)): +\(fresh.count), hasOlder \(hasOlder)")
            return fresh.count
        } catch {
            DebugLog.log("chat", "older failed \(threadId.prefix(8)): \(error)")
            // Leave hasOlder as is; scrolling up again retries.
            return nil
        }
    }

    // MARK: - Sending

    /// Sends a text message. Shows it at once and swaps in the server's copy when it lands.
    public func send(_ text: String, replyTo: ChatMessage? = nil, mentions: [String] = []) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        await send(.text(text, mentions: mentions), replyTo: replyTo)
    }

    public func loadMembers() async {
        guard !membersLoaded else { return }
        membersLoaded = true
        do {
            members = try await session.client.chatMembers(ndcId: ndcId, threadId: threadId)
                .filter { $0.uid != session.uid }
        } catch {
            membersLoaded = false
        }
    }

    /// Changes one of your text messages; shown at once, put back if the server says no.
    public func edit(_ entry: Entry, to text: String) async throws {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard entry.delivery == .sent, entry.message.uid == session.uid, entry.message.isEditableText,
              !text.isEmpty, text != entry.message.content,
              let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        let old = entries[index].message
        entries[index].message.content = text
        entries[index].message.isEdited = true
        do {
            try await session.client.editMessage(ndcId: ndcId, threadId: threadId, messageId: old.messageId, content: text)
            DebugLog.log("chat", "edited \(old.messageId.prefix(8))")
        } catch {
            if let index = entries.firstIndex(where: { $0.id == entry.id }) { entries[index].message = old }
            throw error
        }
    }

    /// Sends a photo, sticker, voice note or text. It shows at once (photos and voice notes from a
    /// local copy) and is swapped for the server's copy when that arrives.
    public func send(_ content: OutgoingContent, replyTo: ChatMessage? = nil) async {
        stopTyping()
        let ref = AminoClient.makeClientRefId()
        let me = myProfile
            ?? entries.last(where: { $0.message.uid == session.uid && $0.message.author != nil })?.message.author
            ?? session.me
            ?? session.uid.map { UserProfile(uid: $0, nickname: "") }
        var pending: ChatMessage
        switch content {
        case .text(let text, _):
            pending = ChatMessage(messageId: "local-\(ref)", threadId: threadId, ndcId: ndcId, author: me, content: text,
                                  createdTime: Date(), clientRefId: ref)
        case .image(let data):
            pending = ChatMessage(messageId: "local-\(ref)", threadId: threadId, ndcId: ndcId, author: me, content: nil,
                                  mediaType: 100, mediaURL: Self.writeLocal(data, ref: ref, ext: "jpg"), createdTime: Date(), clientRefId: ref)
        case .sticker(let sticker):
            pending = ChatMessage(messageId: "local-\(ref)", threadId: threadId, ndcId: ndcId, author: me, content: nil,
                                  type: 3, mediaType: 113, stickerURL: sticker.icon, stickerEmoji: sticker.emoji,
                                  createdTime: Date(), clientRefId: ref)
        case .voice(let data, let duration):
            pending = ChatMessage(messageId: "local-\(ref)", threadId: threadId, ndcId: ndcId, author: me, content: nil,
                                  type: 2, mediaType: 110, mediaURL: Self.writeLocal(data, ref: ref, ext: "m4a"), duration: duration,
                                  createdTime: Date(), clientRefId: ref)
        }
        // Show it in your bubble skin right away.
        pending.bubbleId = entries.last(where: { $0.message.uid == session.uid && $0.message.bubbleId != nil })?.message.bubbleId
        outgoing[ref] = (content, replyTo?.messageId)
        entries.append(Entry(message: pending, delivery: .sending, id: pending.messageId))
        await deliver(ref)
    }

    /// Keeps a copy of outgoing media so it can be shown (and played) before the upload finishes.
    private static func writeLocal(_ data: Data, ref: Int, ext: String) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("outgoing-\(ref).\(ext)")
        return (try? data.write(to: url)) != nil ? url : nil
    }

    /// Tries a failed message again.
    public func retry(_ entry: Entry) async {
        guard case .failed = entry.delivery, let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[index].delivery = .sending
        // Move it back to the bottom, where pending messages live.
        let moved = entries.remove(at: index)
        entries.append(moved)
        guard let ref = moved.message.clientRefId else { return }
        await deliver(ref)
    }

    /// Removes a failed message.
    public func discard(_ entry: Entry) {
        guard entry.delivery != .sent else { return }
        entries.removeAll { $0.id == entry.id }
        if let ref = entry.message.clientRefId { outgoing[ref] = nil }
    }

    /// Joins this chat (public chats can be read before joining).
    public func join() async throws {
        try await session.client.joinChat(ndcId: ndcId, threadId: threadId)
        let fresh = try? await session.client.chat(ndcId: ndcId, threadId: threadId)
        if var fresh {
            fresh.isMember = true
            thread = fresh
            session.publish(.threadChanged(fresh))
        } else {
            thread?.isMember = true
        }
    }

    /// Deletes one of your own sent messages.
    public func delete(_ entry: Entry) async throws {
        guard entry.delivery == .sent, entry.message.uid == session.uid else { return }
        try await session.client.deleteMessage(ndcId: ndcId, threadId: threadId, messageId: entry.message.messageId)
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[index].message.isHidden = true
        }
    }

    /// Adds or removes your emoji reaction on a message, showing the change at once.
    public func toggleReaction(_ emoji: String, on entry: Entry) async {
        let messageId = entry.message.messageId
        // One change per message at a time, so a quick double tap can't race itself.
        guard entry.delivery == .sent, !reacting.contains(messageId),
              let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        reacting.insert(messageId)
        defer { reacting.remove(messageId) }
        let before = entries[index].message.reactions
        var reactions = before
        let key = "emoji:\(emoji)"
        let adding: Bool
        if let i = reactions.firstIndex(where: { $0.key == key }) {
            adding = !reactions[i].isMine
            reactions[i].count += adding ? 1 : -1
            reactions[i].isMine = adding
            if reactions[i].count <= 0 { reactions.remove(at: i) }
        } else {
            adding = true
            reactions.append(ChatMessage.Reaction(emoji: emoji, count: 1, isMine: true))
        }
        entries[index].message.reactions = reactions
        do {
            let fresh = try await session.client.react(emoji, add: adding, ndcId: ndcId, threadId: threadId, messageId: messageId)
            if let i = entries.firstIndex(where: { $0.message.messageId == messageId }) { entries[i].message.reactions = fresh }
        } catch {
            if let i = entries.firstIndex(where: { $0.message.messageId == messageId }) { entries[i].message.reactions = before }
        }
    }

    private func deliver(_ ref: Int) async {
        guard let (content, replyTo) = outgoing[ref] else { return }
        do {
            let sent = try await session.client.send(content, ndcId: ndcId, threadId: threadId, clientRefId: ref, replyTo: replyTo)
            outgoing[ref] = nil
            insert(sent)
            session.publish(.sent(sent))
        } catch {
            if let index = entries.firstIndex(where: { $0.message.clientRefId == ref && $0.delivery != .sent }) {
                entries[index].delivery = .failed(AminoError.wrap(error).message)
            }
        }
    }

    // MARK: - Typing

    /// Call as the user types. Sends "typing" once and "stopped" after a few quiet seconds.
    public func userIsTyping() {
        if !isTyping {
            isTyping = true
            Task { await session.realtime.setTyping(true, ndcId: ndcId, threadId: threadId) }
        }
        typingStopTask?.cancel()
        typingStopTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.stopTyping()
        }
    }

    private func stopTyping() {
        typingStopTask?.cancel()
        guard isTyping else { return }
        isTyping = false
        Task { await session.realtime.setTyping(false, ndcId: ndcId, threadId: threadId) }
    }

    // MARK: - Live updates

    private func handle(_ event: CoreEvent) {
        switch event {
        case .realtime(.message(let message)):
            guard message.threadId == threadId else { return }
            insert(message)
            if let uid = message.uid { setTyping(uid: uid, profile: nil, typing: false) }
            scheduleMarkRead()
        case .realtime(.typing(_, let thread, let users, let started)):
            guard thread == threadId else { return }
            for user in users where user.uid != session.uid {
                setTyping(uid: user.uid, profile: user, typing: started)
            }
        case .realtime(.state(.online)):
            // Subscriptions don't survive a new socket.
            if isVisible {
                Task { await session.realtime.watchTyping(true, ndcId: ndcId, threadId: threadId) }
                followLive(true)
            }
        case .reconnected:
            // Fill in whatever arrived while the socket was down.
            Task { await load() }
        default:
            break
        }
    }

    /// Adds a message from the server, replacing its pending copy or an older version of itself.
    private func insert(_ message: ChatMessage) {
        if let ref = message.clientRefId,
           let index = entries.lastIndex(where: { $0.delivery != .sent && $0.message.clientRefId == ref }) {
            let id = entries[index].id
            entries.remove(at: index)
            guard !knownIds.contains(message.messageId) else { return }
            knownIds.insert(message.messageId)
            entries.insert(Entry(message: message, delivery: .sent, id: id), at: insertionIndex(for: message))
            return
        }
        if knownIds.contains(message.messageId) {
            if let index = entries.lastIndex(where: { $0.message.messageId == message.messageId }) {
                entries[index].message = message
            }
            return
        }
        knownIds.insert(message.messageId)
        entries.insert(Entry(message: message, delivery: .sent, id: message.messageId), at: insertionIndex(for: message))
    }

    /// Sent messages in time order, before any still-pending ones.
    private func insertionIndex(for message: ChatMessage) -> Int {
        var index = entries.endIndex
        while index > entries.startIndex {
            let previous = entries[index - 1]
            if previous.delivery == .sent && previous.message.createdTime <= message.createdTime { break }
            index -= 1
        }
        return index
    }

    private func setTyping(uid: String, profile: UserProfile?, typing: Bool) {
        typingExpiry[uid]?.cancel()
        typingExpiry[uid] = nil
        guard typing, let profile else {
            typingUsers.removeAll { $0.uid == uid }
            return
        }
        if !typingUsers.contains(where: { $0.uid == uid }) { typingUsers.append(profile) }
        // The server forgets typing after 30 s; don't show it forever if the "stopped" frame is lost.
        typingExpiry[uid] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled else { return }
            self?.setTyping(uid: uid, profile: nil, typing: false)
        }
    }

    // MARK: - Read receipts

    private func scheduleMarkRead() {
        guard isVisible else { return }
        markReadTask?.cancel()
        markReadTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            await self?.markRead()
        }
    }

    private func markRead() async {
        guard let newest = entries.last(where: { $0.delivery == .sent })?.message, newest.messageId != lastMarkedRead else { return }
        do {
            try await session.client.markRead(ndcId: ndcId, threadId: threadId, upTo: newest)
            lastMarkedRead = newest.messageId
            session.publish(.read(ndcId: ndcId, threadId: threadId, at: newest.createdTime))
        } catch {
            // Not worth bothering the user; the next message tries again.
        }
    }
}
