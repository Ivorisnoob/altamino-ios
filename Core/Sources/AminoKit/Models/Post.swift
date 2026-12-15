import Foundation

/// A blog post in a community feed.
public struct Post: Sendable, Hashable, Identifiable, Decodable {
    public let blogId: String
    public var ndcId: Int
    public var author: UserProfile?
    public var title: String
    public var content: String
    public var media: [MediaItem]
    public var cover: URL?
    public var createdTime: Date
    public var likes: Int
    public var isLiked: Bool
    public var commentsCount: Int
    public var type: Int

    public var id: String { blogId }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let id = c.nonEmptyString("blogId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "post without id"))
        }
        blogId = id
        ndcId = c.int("ndcId") ?? 0
        author = c.value("author", UserProfile.self)
        title = c.string("title") ?? ""
        content = c.string("content") ?? ""
        media = c.media("mediaList")
        createdTime = c.date("createdTime") ?? .distantPast
        likes = c.int("votesCount") ?? 0
        isLiked = (c.int("votedValue") ?? 0) != 0
        commentsCount = c.int("commentsCount") ?? 0
        type = c.int("type") ?? 0
        let style = c.object("extensions")?.object("style")
        cover = style?.media("coverMediaList").first { $0.url != nil }?.url
            ?? c.object("metadata")?.url("coverImage")
            ?? media.first { $0.isImage && $0.url != nil }?.url
    }
}

/// One page of a feed.
public struct PostPage: Sendable, Decodable {
    public var posts: [Post]
    public var nextPageToken: String?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        posts = c.list("blogList", of: Post.self)
        nextPageToken = c.object("paging")?.nonEmptyString("nextPageToken")
    }
}

/// Amino's post formatting: [BCIUS] line markers, [IMG=key] pictures and AltMark tags.
public enum PostMarkup {
    public struct Line: Sendable, Hashable {
        public var text: String
        public var bold = false
        public var centered = false
        public var italic = false
        public var underline = false
        public var strike = false
        /// A picture placed by [IMG=key].
        public var imageKey: String?
    }

    public static func lines(_ source: String) -> [Line] {
        source.components(separatedBy: "\n").map(parse)
    }

    /// Text without any tags, for previews.
    public static func plain(_ source: String) -> String {
        lines(source).compactMap { $0.imageKey == nil ? $0.text : nil }.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parse(_ raw: String) -> Line {
        var line = Line(text: raw)
        var text = Substring(raw)
        // A leading [BCIUS…] marker styles the whole line.
        if text.hasPrefix("["), let close = text.firstIndex(of: "]") {
            let marker = text[text.index(after: text.startIndex)..<close].uppercased()
            if marker.hasPrefix("IMG=") {
                line.imageKey = String(text[text.index(text.startIndex, offsetBy: 5)..<close])
                line.text = ""
                return line
            }
            if !marker.isEmpty, marker.allSatisfy({ "BCIUS".contains($0) }) {
                line.bold = marker.contains("B")
                line.centered = marker.contains("C")
                line.italic = marker.contains("I")
                line.underline = marker.contains("U")
                line.strike = marker.contains("S")
                text = text[text.index(after: close)...]
            }
        }
        line.text = stripTags(String(text))
        return line
    }

    /// Removes AltMark tags like [COLOR=pink], [/COLOR], [H1], [DIV].
    private static func stripTags(_ text: String) -> String {
        guard text.contains("[") else { return text }
        return text.replacingOccurrences(of: #"\[/?[A-Z][A-Z0-9]*(=[^\]]*)?\]"#, with: "", options: [.regularExpression, .caseInsensitive])
    }
}
