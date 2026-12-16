import AminoKit
import Foundation
import Observation
import os

/// The signed-in app: one per account. Owns the API client and the realtime connection, restores
/// the session at launch, and hands out chat lists and chat rooms that stay live on their own.
@MainActor
@Observable
public final class AminoSession {
    public enum Phase: Equatable, Sendable {
        case signedOut
        case signedIn(uid: String)
    }

    public private(set) var phase: Phase
    /// The signed-in user's global profile.
    public private(set) var me: UserProfile?
    public private(set) var realtimeState: RealtimeState = .offline
    /// Coins in the wallet, once loaded.
    public private(set) var coins: Int?
    /// What's live in each chat (voice chats and the like).
    public let lives = LiveBoard()
    /// Keep the websocket open in the background (set while in a voice chat, which keeps the
    /// app running through its audio).
    public var keepsConnectionAlive = false

    public let client: AminoClient
    public let realtime: RealtimeConnection
    @ObservationIgnored let bus = EventBus()
    @ObservationIgnored private var started = false
    @ObservationIgnored private var hasBeenOnline = false
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private let log = Logger(subsystem: "top.altamino.core", category: "session")

    public var uid: String? {
        if case .signedIn(let uid) = phase { return uid }
        return nil
    }

    public init(store: SessionStore = KeychainSessionStore(), server: ServerConfiguration = .altamino) {
        let deviceID: String
        if let saved = store.loadDeviceID(), Signing.isValidDeviceID(saved) {
            deviceID = saved
        } else {
            deviceID = Signing.makeDeviceID()
            store.saveDeviceID(deviceID)
        }
        let credentials = store.loadCredentials()
        // Saving happens inside the client's callback, so every change is kept, however it happened.
        let relay = CredentialsRelay(store: store)
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("AltAmino", isDirectory: true)
        client = AminoClient(deviceID: deviceID, server: server, credentials: credentials, cacheRoot: caches) { relay.changed($0) }
        realtime = RealtimeConnection(client: client)
        phase = credentials.map { .signedIn(uid: $0.uid) } ?? .signedOut
        relay.onChange { [weak self] credentials in
            Task { @MainActor in self?.credentialsChanged(credentials) }
        }
    }

    /// Call once at launch.
    public func start() async {
        guard !started else { return }
        started = true
        eventTask = Task { [weak self, realtime] in
            for await event in realtime.events {
                self?.handle(event)
            }
        }
        if case .signedIn = phase {
            await realtime.start()
            await loadMe()
        }
    }

    // MARK: - Signing in and out

    public func signIn(email: String, password: String) async throws {
        let result = try await client.signIn(email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
        me = result.profile
        phase = .signedIn(uid: result.credentials.uid)
        await realtime.start()
        if me == nil { await loadMe() }
    }

    public func signOut() async {
        await realtime.stop()
        await client.signOut()
        me = nil
        phase = .signedOut
    }

    private func credentialsChanged(_ credentials: Credentials?) {
        guard credentials == nil, phase != .signedOut else { return }
        // The server rejected the saved login (password changed, account banned).
        log.info("session ended by the server")
        me = nil
        phase = .signedOut
        Task { await realtime.stop() }
    }

    /// Your profile changed (from editing it).
    func didUpdate(_ profile: UserProfile) {
        if profile.uid == uid && profile.ndcId == 0 { me = profile }
    }

    public func loadMe() async {
        guard let uid else { return }
        async let profile = try? client.profile(uid: uid)
        async let wallet = try? client.coins()
        if let profile = await profile { me = profile }
        if let wallet = await wallet { coins = wallet }
    }

    /// Reads the wallet again (after buying something).
    public func refreshWallet() async {
        if let wallet = try? await client.coins() { coins = wallet }
    }

    // MARK: - App lifecycle

    /// The app came to the foreground: reconnect now instead of waiting out the backoff.
    public func resume() async {
        guard case .signedIn = phase else { return }
        await realtime.reconnectNow()
    }

    /// The app went to the background. iOS drops sockets there anyway; closing it is cleaner.
    /// A voice chat keeps it open: the app stays running for its audio.
    public func suspend() async {
        guard !keepsConnectionAlive else { return }
        await realtime.stop()
    }

    // MARK: - Shared state

    public func communityList() -> CommunityList { CommunityList(session: self) }
    public func chatList(ndcId: Int) -> ChatList { ChatList(session: self, ndcId: ndcId) }
    public func chatRoom(ndcId: Int, threadId: String, thread: ChatThread? = nil) -> ChatRoom {
        ChatRoom(session: self, ndcId: ndcId, threadId: threadId, thread: thread)
    }

    /// Everything the shared state reacts to, delivered on the main actor. The realtime connection's
    /// own `events` stream has a single reader (this session), so use this instead.
    public func subscribe(_ handler: @escaping @MainActor (CoreEvent) -> Void) -> EventSubscription {
        bus.subscribe(handler)
    }

    func publish(_ event: CoreEvent) {
        bus.publish(event)
    }

    private func handle(_ event: RealtimeEvent) {
        if case .state(let state) = event {
            realtimeState = state
            if state == .online {
                if hasBeenOnline { bus.publish(.reconnected) }
                hasBeenOnline = true
            }
        }
        if case .live(let live) = event { lives.apply(live) }
        if case .message(let message) = event { lives.note(message) }
        bus.publish(.realtime(event))
    }
}
