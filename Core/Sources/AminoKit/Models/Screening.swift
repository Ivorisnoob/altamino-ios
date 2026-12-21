import Foundation

/// One thing in a screening room's playlist. The server keeps the playlist as the host's app sent
/// it; this is the shape AltAmino's Android app and Amino use:
/// {type, url, title, author, duration, isDone, mediaList}.
public struct ScreeningItem: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable {
        /// A video file on the host's phone.
        case video
        /// A YouTube video ("ytv://ID").
        case youtube
        /// A song or other audio file on the host's phone.
        case audio
        case other(Int)

        public init(rawValue: Int) {
            switch rawValue {
            case 1: self = .video
            case 2: self = .youtube
            case 3: self = .audio
            default: self = .other(rawValue)
            }
        }

        public var rawValue: Int {
            switch self {
            case .video: 1
            case .youtube: 2
            case .audio: 3
            case .other(let value): value
            }
        }
    }

    /// Items have no id on the wire. New ones get a random id; ones read from the server get one
    /// from their place and address, so a list sent again keeps its ids.
    public var id: String
    public var kind: Kind
    /// "ytv://ID" for YouTube; for files, the path on the host's phone (meaningless to anyone else).
    public var url: String
    public var title: String
    public var author: String?
    /// Seconds; 0 while unknown.
    public var duration: Double
    /// It has been played through.
    public var isDone: Bool

    public init(id: String = UUID().uuidString, kind: Kind, url: String, title: String, author: String? = nil,
                duration: Double = 0, isDone: Bool = false) {
        self.id = id
        self.kind = kind
        self.url = url
        self.title = title
        self.author = author
        self.duration = duration
        self.isDone = isDone
    }

    /// A YouTube video.
    public static func youtube(id videoId: String, title: String, author: String? = nil, duration: Double = 0) -> ScreeningItem {
        ScreeningItem(kind: .youtube, url: "ytv://" + videoId, title: title, author: author, duration: duration)
    }

    public var youtubeId: String? {
        guard url.hasPrefix("ytv://") else { return nil }
        let id = String(url.dropFirst(6))
        return id.isEmpty ? nil : id
    }

    /// The YouTube thumbnail, for YouTube items.
    public var thumbnailURL: URL? {
        youtubeId.flatMap { URL(string: "https://i.ytimg.com/vi/\($0)/hqdefault.jpg") }
    }

    public var isAudioOnly: Bool { kind == .audio }

    init?(json: JSONValue, index: Int) {
        guard case .object(let o) = json else { return nil }
        let url = o["url"]?.string ?? o["mediaList"]?.array?.first?.array?.dropFirst().first?.string ?? ""
        let title = o["title"]?.string ?? ""
        guard !url.isEmpty || !title.isEmpty else { return nil }
        self.init(id: "\(index)|\(url)", kind: Kind(rawValue: o["type"]?.int ?? 1), url: url,
                  title: title.isEmpty ? "Untitled" : title,
                  author: o["author"]?.string.flatMap { $0.isEmpty ? nil : $0 },
                  duration: o["duration"]?.double ?? 0,
                  isDone: o["isDone"]?.bool ?? false)
    }

    var json: JSONValue {
        var o: [String: JSONValue] = [
            "type": .int(kind.rawValue),
            "url": .string(url),
            "title": .string(title),
            "author": author.map(JSONValue.string) ?? .null,
            "duration": .double(duration),
            "isDone": .bool(isDone),
            "mediaList": .null,
        ]
        if kind == .youtube {
            // As Amino's clients write it: one YouTube media entry with the title and channel.
            var extra: [String: JSONValue] = ["fileName": .string(title)]
            if let author { extra["author"] = .string(author) }
            o["mediaList"] = .array([.array([.int(103), .string(url), .string(title), .null, .null, .object(extra)])])
        }
        return .object(o)
    }
}

/// A screening room's playlist and what's playing.
public struct ScreeningPlaylist: Sendable, Hashable {
    /// What the host's player is doing (the playlist's currentItemStatus).
    public enum Status: Int, Sendable, Hashable {
        case idle = 0
        case loading = 1
        case playing = 2
        case paused = 3
        case finished = 4
    }

    public var items: [ScreeningItem]
    public var currentIndex: Int?
    public var status: Status

    public init(items: [ScreeningItem] = [], currentIndex: Int? = nil, status: Status = .idle) {
        self.items = items
        self.currentIndex = currentIndex
        self.status = status
    }

    public var current: ScreeningItem? {
        guard let currentIndex, items.indices.contains(currentIndex) else { return nil }
        return items[currentIndex]
    }

    public init(json: JSONValue) {
        let items = json["items"]?.array?.enumerated().compactMap { ScreeningItem(json: $0.element, index: $0.offset) } ?? []
        let index = json["currentItemIndex"]?.int
        self.init(items: items,
                  currentIndex: index.flatMap { items.indices.contains($0) ? $0 : nil },
                  status: Status(rawValue: json["currentItemStatus"]?.int ?? 0) ?? .playing)
    }

    public var json: JSONValue {
        var o: [String: JSONValue] = [
            "items": .array(items.map(\.json)),
            "currentItemStatus": .int(status.rawValue),
        ]
        if let currentIndex { o["currentItemIndex"] = .int(currentIndex) }
        return .object(o)
    }

    /// The server rejects playlists over 32 KB or 200 items.
    public static let maxItems = 200
}

/// What a screening room's presenter tells the room about twice a second, over the media
/// connection: {"t":1, "mute":1, "lv":0.2, "pr":0.884, "ao":true}.
public struct ScreeningBeat: Sendable, Equatable {
    public var micMuted: Bool
    /// The presenter's mic level (0...1).
    public var level: Double
    /// How far into the current item (0...1).
    public var progress: Double
    /// It's a song: there's no picture.
    public var audioOnly: Bool

    public init(micMuted: Bool, level: Double, progress: Double, audioOnly: Bool) {
        self.micMuted = micMuted
        self.level = level
        self.progress = progress
        self.audioOnly = audioOnly
    }

    public init?(data: Data) {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (o["t"] as? NSNumber)?.intValue == 1 else { return nil }
        micMuted = (o["mute"] as? NSNumber)?.intValue ?? 0 != 0
        level = (o["lv"] as? NSNumber)?.doubleValue ?? 0
        progress = min(max((o["pr"] as? NSNumber)?.doubleValue ?? 0, 0), 1)
        audioOnly = (o["ao"] as? NSNumber)?.boolValue ?? false
    }

    public var data: Data {
        let rounded = (progress * 1000).rounded() / 1000
        let level = (self.level * 10).rounded() / 10
        let o: [String: Any] = ["t": 1, "mute": micMuted ? 1 : 0, "lv": level, "pr": rounded, "ao": audioOnly]
        return (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])) ?? Data()
    }
}

/// A YouTube video as the server serves it to screening rooms: it downloads the video once, then
/// hands out a plain mp4. Ask again while it's pending.
public enum YouTubeVideo: Sendable, Equatable {
    case pending
    case ready(url: URL, resolution: String?, duration: Double)
    case failed(String)
}

extension YouTubeVideo: Decodable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        switch c.string("status") {
        case "ready":
            if let url = c.string("url").flatMap(URL.init(string:)) {
                self = .ready(url: url, resolution: c.string("resolution"), duration: c.double("duration") ?? 0)
            } else {
                self = .failed("The video has no address.")
            }
        case "failed":
            self = .failed(c.string("message") ?? "unavailable")
        default:
            self = .pending
        }
    }
}

public extension ScreeningItem {
    /// The YouTube video id in a link someone pasted: watch?v=, youtu.be/, shorts/, live/, embed/,
    /// music.youtube, or a bare 11-character id.
    static func youtubeId(in text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let isId: (Substring) -> Bool = { id in
            id.count == 11 && id.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" } && id.allSatisfy(\.isASCII)
        }
        if isId(Substring(trimmed)) { return trimmed }
        guard let components = URLComponents(string: trimmed.hasPrefix("http") ? trimmed : "https://" + trimmed),
              let host = components.host?.lowercased() else { return nil }
        if host.hasSuffix("youtu.be") {
            let id = components.path.split(separator: "/").first ?? ""
            return isId(id) ? String(id) : nil
        }
        guard host.hasSuffix("youtube.com") || host.hasSuffix("youtube-nocookie.com") else { return nil }
        if let v = components.queryItems?.first(where: { $0.name == "v" })?.value, isId(Substring(v)) { return v }
        let parts = components.path.split(separator: "/")
        if parts.count >= 2, ["shorts", "live", "embed", "v"].contains(parts[0]), isId(parts[1]) { return String(parts[1]) }
        return nil
    }
}
