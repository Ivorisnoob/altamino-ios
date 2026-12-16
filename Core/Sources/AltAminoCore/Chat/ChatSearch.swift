import Foundation
import Observation

/// Finding messages in one chat. The server has no message search, so it looks through what's
/// loaded and, when asked, pages further back through the history.
@MainActor
@Observable
public final class ChatSearch {
    public var query = "" { didSet { if query != oldValue { refresh(keepPosition: false) } } }
    /// Entry ids of the matches, newest first.
    public private(set) var matches: [String] = []
    /// Which match is shown; 0 is the newest.
    public private(set) var position = 0
    public private(set) var isSearchingOlder = false

    @ObservationIgnored private let room: ChatRoom

    public init(room: ChatRoom) { self.room = room }

    public var current: String? { matches.indices.contains(position) ? matches[position] : nil }
    public var canSearchOlder: Bool { room.hasOlder && !trimmed.isEmpty }

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Towards older messages.
    public func older() {
        if position + 1 < matches.count { position += 1 }
    }

    /// Towards newer messages.
    public func newer() {
        if position > 0 { position -= 1 }
    }

    /// Loads older history until it finds more matches (or has looked through `pages` pages).
    public func searchOlder(pages: Int = 10) async {
        guard canSearchOlder, !isSearchingOlder else { return }
        isSearchingOlder = true
        defer { isSearchingOlder = false }
        let before = matches.count
        for _ in 0..<pages where room.hasOlder {
            await room.loadOlder()
            refresh(keepPosition: true)
            if matches.count > before { break }
        }
        if matches.count > before { position = before } // the first one further back
    }

    /// Call when the room's messages change, so new ones are searched too.
    public func refresh(keepPosition: Bool) {
        let text = trimmed
        let showing = current
        guard !text.isEmpty else { matches = []; position = 0; return }
        matches = room.entries.reversed().compactMap { entry in
            guard !entry.message.isHidden, let content = entry.message.content,
                  content.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil else { return nil }
            return entry.id
        }
        if keepPosition, let showing, let index = matches.firstIndex(of: showing) {
            position = index
        } else {
            position = 0
        }
    }
}
