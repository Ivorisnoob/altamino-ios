import AltAminoCore
import AminoKit
import AVFoundation
import Foundation
import LiveKit
import Observation

/// The picture a screening room's presenter is showing. Hand it to `ScreeningScreen`.
public final class ScreenFeed: Identifiable, @unchecked Sendable {
    public let id: ObjectIdentifier
    let track: VideoTrack

    init(_ track: VideoTrack) {
        self.track = track
        id = ObjectIdentifier(track)
    }
}

/// A screening room as this app sees it: what's on screen and the playlist for everyone, and for
/// the presenter, the player and the playlist controls.
///
/// How Amino's screening rooms work: the presenter's phone plays the video and shows it to the room
/// as a screen share, with its sound mixed into their audio; it tells the room where it is twice a
/// second (`ScreeningBeat`). The playlist is a JSON document the server keeps for the room; the
/// presenter writes it, everyone else is sent it.
@MainActor
@Observable
public final class ScreeningRoom {
    /// What's on screen (nil until the presenter shows something, or between videos).
    public private(set) var screen: ScreenFeed?
    /// The presenter's latest word on where they are.
    public private(set) var beat: ScreeningBeat?
    /// Who's presenting, once known.
    public private(set) var presenterUid: String?
    /// Set while you're the presenter.
    public private(set) var player: ScreeningPlayer?
    /// What's being got ready to play (a YouTube video the server is still fetching).
    public private(set) var preparing: String?

    public var isPresenting: Bool { player != nil }
    public var playlist: ScreeningPlaylist { draft ?? session.lives.status(threadId: threadId).playlist ?? ScreeningPlaylist() }
    public var current: ScreeningItem? { playlist.current }
    /// How far into the current item (0...1), for everyone.
    public var progress: Double { player?.progress ?? beat?.progress ?? 0 }
    public var isPaused: Bool {
        if let player { return !player.isPlaying && !player.isBuffering && current != nil }
        return playlist.status == .paused
    }
    /// The current item has no picture.
    public var isAudioOnly: Bool { player.map { !$0.hasVideo } ?? beat?.audioOnly ?? current?.isAudioOnly ?? false }
    /// Items you can play here: YouTube videos, and files you added from this phone.
    public func canPlay(_ item: ScreeningItem) -> Bool {
        item.youtubeId != nil || files[item.id] != nil
    }

    let ndcId: Int
    let threadId: String
    @ObservationIgnored private let session: AminoSession
    @ObservationIgnored private let media: LiveMedia
    @ObservationIgnored private let tell: (String) -> Void
    /// Whether the presenter's mic is on (for the beat).
    @ObservationIgnored var isMicOn: () -> Bool = { false }
    /// Who a media identity is.
    @ObservationIgnored var uidForIdentity: (String) -> String? = { _ in nil }

    /// The presenter's copy of the playlist (sent to the server as it changes).
    private var draft: ScreeningPlaylist?
    /// Files added on this phone, by item.
    @ObservationIgnored private var files: [String: URL] = [:]
    @ObservationIgnored private var beats: Task<Void, Never>?
    @ObservationIgnored private var sending: Task<Void, Never>?
    @ObservationIgnored private var unsent: ScreeningPlaylist?
    /// Bumped by each play, so an older one still loading gives way.
    @ObservationIgnored private var playToken = 0

    init(session: AminoSession, media: LiveMedia, ndcId: Int, threadId: String, tell: @escaping (String) -> Void) {
        self.session = session
        self.media = media
        self.ndcId = ndcId
        self.threadId = threadId
        self.tell = tell
    }

    // MARK: - Everyone

    /// Fetches the playlist after joining (it's sent only when it changes).
    func joined() async {
        do {
            let playlist = try await session.realtime.screeningPlaylist(ndcId: ndcId, threadId: threadId)
            if draft == nil { session.lives.setPlaylist(playlist, threadId: threadId) }
        } catch {
            // Not a member, or nobody is presenting yet: the push will bring it.
            DebugLog.log("live", "no playlist yet: \(error)")
        }
    }

    func screenChanged() {
        guard let shown = media.screen else {
            screen = nil
            return
        }
        if screen?.id != ObjectIdentifier(shown.track) { screen = ScreenFeed(shown.track) }
        presenterUid = uidForIdentity(shown.identity) ?? presenterUid
    }

    func received(_ beat: ScreeningBeat, identity: String) {
        if self.beat != beat { self.beat = beat }
        if presenterUid == nil { presenterUid = uidForIdentity(identity) }
    }

    // MARK: - Presenting

    /// Becomes the room's presenter, keeping the playlist an earlier presenter left.
    func startPresenting() async {
        guard player == nil else { return }
        let player = ScreeningPlayer()
        player.onFinished = { [weak self] in Task { await self?.finishedCurrent() } }
        player.onFailed = { [weak self] message in
            self?.tell("Couldn't play this one: \(message)")
            Task { await self?.finishedCurrent() }
        }
        self.player = player
        presenterUid = session.uid
        var list = (try? await session.realtime.screeningPlaylist(ndcId: ndcId, threadId: threadId)) ?? ScreeningPlaylist()
        list.status = .idle
        list.currentIndex = nil
        publish(list)
        startBeats()
    }

    /// Stops playing and sending (leaving, or the room ended).
    func stop() {
        beats?.cancel()
        beats = nil
        playToken += 1
        player?.stop()
        player = nil
        preparing = nil
        screen = nil
    }

    /// The media connection was made again: show the screen on the new one.
    func mediaReconnected() async {
        guard let player, player.hasVideo, player.currentItemExists else { return }
        if let capturer = try? await media.publishScreen() { player.attach(capturer) }
    }

    /// Adds a YouTube video from a pasted link. Plays it when nothing is playing.
    @discardableResult
    public func addYouTube(_ link: String) async -> Bool {
        guard let videoId = ScreeningItem.youtubeId(in: link) else {
            tell("That isn't a YouTube link.")
            return false
        }
        guard playlist.items.count < ScreeningPlaylist.maxItems else {
            tell("The playlist is full.")
            return false
        }
        // Ask the server for it now: it may need a minute to fetch.
        Task { _ = try? await session.client.youTubeVideo(id: videoId) }
        let details = await YouTubeDetails.fetch(videoId)
        let item = ScreeningItem.youtube(id: videoId, title: details?.title ?? "YouTube video", author: details?.author)
        append(item)
        return true
    }

    /// Adds a video or song from this phone (copied, so the original can go away).
    public func addFile(_ url: URL, title: String) async {
        guard playlist.items.count < ScreeningPlaylist.maxItems else {
            tell("The playlist is full.")
            return
        }
        let id = UUID().uuidString
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Screening", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appendingPathComponent(id).appendingPathExtension(url.pathExtension.isEmpty ? "mp4" : url.pathExtension)
        do {
            try? FileManager.default.removeItem(at: copy)
            try FileManager.default.copyItem(at: url, to: copy)
        } catch {
            tell("Couldn't add that file.")
            return
        }
        let asset = AVURLAsset(url: copy)
        let hasVideo = !((try? await asset.loadTracks(withMediaType: .video)) ?? []).isEmpty
        let seconds = (try? await asset.load(.duration).seconds) ?? 0
        files[id] = copy
        append(ScreeningItem(id: id, kind: hasVideo ? .video : .audio, url: copy.absoluteString, title: title,
                             duration: seconds.isFinite ? seconds : 0))
    }

    private func append(_ item: ScreeningItem) {
        var list = playlist
        list.items.append(item)
        publish(list)
        if list.currentIndex == nil || list.status == .idle || list.status == .finished {
            Task { await play(item.id) }
        }
    }

    /// Plays an item from the start.
    public func play(_ id: ScreeningItem.ID) async {
        guard let player, let index = playlist.items.firstIndex(where: { $0.id == id }) else { return }
        let item = playlist.items[index]
        guard canPlay(item) else {
            tell("That file is on the phone of whoever added it.")
            return
        }
        playToken += 1
        let token = playToken
        var list = playlist
        list.currentIndex = index
        list.status = .loading
        publish(list)
        do {
            let url = try await source(for: item, token: token)
            guard token == playToken else { return }
            preparing = nil
            let capturer = item.isAudioOnly ? nil : try await media.publishScreen()
            if item.isAudioOnly { await media.unpublishScreen() }
            try await player.load(url, capturer: capturer)
            guard token == playToken else { return }
            update(id) {
                $0.isDone = false
                if player.duration > 0 { $0.duration = player.duration }
            }
            setStatus(.playing)
        } catch {
            guard token == playToken else { return }
            preparing = nil
            if !(error is CancellationError) { tell(AminoError.wrap(error).message) }
            setStatus(.idle)
        }
    }

    /// Where to play an item from. YouTube videos come from the server's copy, which can take a
    /// while the first time.
    private func source(for item: ScreeningItem, token: Int) async throws -> URL {
        if let file = files[item.id] { return file }
        guard let videoId = item.youtubeId else { throw AminoError(.decoding, message: "Can't play this item.") }
        let started = Date()
        while true {
            try Task.checkCancellation()
            guard token == playToken else { throw CancellationError() }
            switch try await session.client.youTubeVideo(id: videoId) {
            case .ready(let url, _, _):
                return url
            case .failed(let message):
                throw AminoError(.decoding, message: "YouTube video unavailable (\(message)).")
            case .pending:
                guard Date().timeIntervalSince(started) < 240 else {
                    throw AminoError(.network(.timedOut), message: "The video took too long to get ready. Try again in a bit.")
                }
                preparing = item.title
                try await Task.sleep(for: .seconds(2.5))
            }
        }
    }

    public func togglePlay() {
        guard let player, current != nil else { return }
        if player.isPlaying || player.isBuffering {
            player.pause()
            setStatus(.paused)
        } else {
            player.play()
            setStatus(.playing)
        }
    }

    public func seek(toFraction fraction: Double) {
        player?.seek(toFraction: fraction)
    }

    public func skip(by seconds: Double) {
        player?.skip(by: seconds)
    }

    /// The next item that can be played here, after the current one.
    private var nextId: ScreeningItem.ID? {
        let list = playlist
        let start = (list.currentIndex ?? -1) + 1
        guard start < list.items.count else { return nil }
        return list.items[start...].first(where: canPlay)?.id
    }

    public var hasNext: Bool { nextId != nil }

    public func playNext() async {
        if let nextId { await play(nextId) }
    }

    public func remove(_ id: ScreeningItem.ID) {
        var list = playlist
        guard let index = list.items.firstIndex(where: { $0.id == id }) else { return }
        if index == list.currentIndex {
            playToken += 1
            player?.stop()
            preparing = nil
            list.currentIndex = nil
            list.status = .idle
            Task { await media.unpublishScreen() }
        } else if let current = list.currentIndex, index < current {
            list.currentIndex = current - 1
        }
        list.items.remove(at: index)
        if let file = files.removeValue(forKey: id) { try? FileManager.default.removeItem(at: file) }
        publish(list)
    }

    public func move(from source: IndexSet, to destination: Int) {
        var list = playlist
        let currentId = list.current?.id
        list.items.move(fromOffsets: source, toOffset: destination)
        list.currentIndex = currentId.flatMap { id in list.items.firstIndex { $0.id == id } }
        publish(list)
    }

    private func finishedCurrent() async {
        guard let id = current?.id else { return }
        update(id) { $0.isDone = true }
        if let nextId {
            await play(nextId)
        } else {
            setStatus(.finished)
        }
    }

    private func update(_ id: ScreeningItem.ID, _ change: (inout ScreeningItem) -> Void) {
        var list = playlist
        guard let index = list.items.firstIndex(where: { $0.id == id }) else { return }
        change(&list.items[index])
        publish(list)
    }

    private func setStatus(_ status: ScreeningPlaylist.Status) {
        var list = playlist
        guard list.status != status else { return }
        list.status = status
        publish(list)
    }

    /// Keeps the playlist here and sends it to the room, the latest version only when changes
    /// come quicker than the server answers.
    private func publish(_ list: ScreeningPlaylist) {
        draft = list
        session.lives.setPlaylist(list, threadId: threadId)
        unsent = list
        guard sending == nil else { return }
        sending = Task { [weak self] in
            while let self, let next = self.unsent {
                self.unsent = nil
                do {
                    try await self.session.realtime.setScreeningPlaylist(next, ndcId: self.ndcId, threadId: self.threadId)
                } catch {
                    DebugLog.log("live", "playlist not sent: \(error)")
                }
            }
            self?.sending = nil
        }
    }

    /// Tells the room where you are, twice a second, as Amino's presenters do.
    private func startBeats() {
        beats?.cancel()
        beats = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let player = self.player else { return }
                let beat = ScreeningBeat(micMuted: !self.isMicOn(), level: Double(self.media.localLevel),
                                         progress: player.progress, audioOnly: !player.hasVideo)
                await self.media.send(beat)
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }
}

/// A YouTube video's title and channel, from YouTube's public oEmbed endpoint (no key needed).
enum YouTubeDetails {
    struct Details: Decodable, Sendable {
        let title: String
        let author: String?
        enum CodingKeys: String, CodingKey {
            case title
            case author = "author_name"
        }
    }

    static func fetch(_ videoId: String) async -> Details? {
        var components = URLComponents(string: "https://www.youtube.com/oembed")
        components?.queryItems = [
            URLQueryItem(name: "url", value: "https://www.youtube.com/watch?v=\(videoId)"),
            URLQueryItem(name: "format", value: "json"),
        ]
        guard let url = components?.url,
              let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(Details.self, from: data)
    }
}
