import Foundation

/// A blog post, or a wiki entry (Amino's "item"), which is a post with a title, properties and
/// keywords that lives in the community's catalog. Both use the same endpoints apart from the
/// path ("blog" or "item"), so likes, comments, links and the detail screen are shared.
public struct Post: Sendable, Hashable, Identifiable, Decodable {
    public enum Kind: Sendable, Hashable {
        case blog, wiki

        /// The path segment and the key the server answers with.
        public var path: String { self == .blog ? "blog" : "item" }
    }

    public let kind: Kind
    public let postId: String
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
    /// Wiki only: rows like "Rating ★★★★" or "Birthday: …".
    public var props: [WikiProperty]
    /// Wiki only.
    public var keywords: [String]
    /// Wiki only: the entry's background colour (#RRGGBB).
    public var backgroundColor: String?
    /// Wiki only: a picture behind the entry.
    public var backgroundImage: URL?
    /// Wiki only: approved for the catalog. Only these can be saved by other members.
    public var isCurated: Bool
    /// Wiki only: on your Wikis tab (yours, or saved). nil until the entry itself is loaded.
    public var inMyFavorites: Bool?
    /// Coins people gave the post ("props").
    public var tip: TipInfo

    public var id: String { postId }
    public var isWiki: Bool { kind == .wiki }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        if let id = c.nonEmptyString("itemId") {
            kind = .wiki
            postId = id
        } else if let id = c.nonEmptyString("blogId") {
            kind = .blog
            postId = id
        } else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "post without id"))
        }
        ndcId = c.int("ndcId") ?? 0
        author = c.value("author", UserProfile.self)
        title = c.string("title") ?? c.string("label") ?? ""
        content = c.string("content") ?? ""
        media = c.media("mediaList")
        createdTime = c.date("createdTime") ?? .distantPast
        likes = c.int("votesCount") ?? 0
        isLiked = (c.int("votedValue") ?? 0) != 0
        commentsCount = c.int("commentsCount") ?? 0
        type = c.int("type") ?? 0
        let extensions = c.object("extensions")
        props = extensions?.list("props", of: WikiProperty.self) ?? []
        keywords = (c.string("keywords") ?? "").split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let style = extensions?.object("style")
        backgroundColor = style?.nonEmptyString("backgroundColor")
        backgroundImage = style?.media("backgroundMediaList").first { $0.isImage && $0.url != nil }?.url
        // The server shows a curated entry's author with role 254 and keeps the real one here.
        isCurated = c.object("author")?.contains(AnyKey("catalogAuthorRole")) ?? false
        tip = c.value("tipInfo", TipInfo.self) ?? TipInfo()
        cover = style?.media("coverMediaList").first { $0.url != nil }?.url
            ?? c.object("metadata")?.url("coverImage")
            ?? media.first { $0.isImage && $0.url != nil }?.url
    }
}

/// Props on a post: how many coins it got, from how many people, and what you can give.
public struct TipInfo: Sendable, Hashable, Decodable {
    public var coins: Int = 0
    public var tippersCount = 0
    public var isTippable = true
    public var minCoins = 1
    public var maxCoins = 500
    /// The amounts offered as one-tap choices.
    public var presets: [Int] = [2, 10, 50]

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        coins = Int((c.double("tippedCoins") ?? 0).rounded())
        tippersCount = c.int("tippersCount") ?? 0
        isTippable = c.bool("tippable") ?? true
        minCoins = max(1, c.int("tipMinCoin") ?? 1)
        maxCoins = max(minCoins, c.int("tipMaxCoin") ?? 500)
        let options = c.list("tipOptionList", of: TipOption.self).compactMap(\.value).filter { $0 >= minCoins && $0 <= maxCoins }
        if !options.isEmpty { presets = options }
    }

    private struct TipOption: Decodable {
        var value: Int?
        init(from decoder: Decoder) throws {
            value = try decoder.container(keyedBy: AnyKey.self).int("value")
        }
    }
}

/// Someone who gave a post props, and how much in all.
public struct Tipper: Sendable, Hashable, Identifiable, Decodable {
    public var user: UserProfile
    public var coins: Int
    public var lastTipped: Date?

    public var id: String { user.uid }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let user = c.value("tipper", UserProfile.self) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "tip without tipper"))
        }
        self.user = user
        coins = Int((c.double("totalTippedCoins") ?? 0).rounded())
        lastTipped = c.date("lastTippedTime")
    }
}

/// One row of a wiki entry's details.
public struct WikiProperty: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Hashable, Codable, CaseIterable {
        case text, date
        case stars = "levelStar"
        case hearts = "levelHeart"
        case cost = "levelCost"
    }

    public var title: String
    public var kind: Kind
    public var value: String

    /// For stars, hearts and cost: how many of five.
    public var level: Int? {
        kind == .text || kind == .date ? nil : Int(value).map { min(5, max(0, $0)) }
    }

    public init(title: String, kind: Kind, value: String) {
        self.title = title
        self.kind = kind
        self.value = value
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        title = c.string("title") ?? ""
        kind = c.string("type").flatMap(Kind.init(rawValue:)) ?? .text
        value = c.string("value") ?? c.int("value").map(String.init) ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        try c.encode(title, forKey: AnyKey("title"))
        try c.encode(kind.rawValue, forKey: AnyKey("type"))
        try c.encode(value, forKey: AnyKey("value"))
    }
}

/// A folder in a community's wiki catalog.
public struct WikiCategory: Sendable, Hashable, Identifiable, Decodable {
    /// The catalog's top: curated entries and the top-level folders.
    public static let rootId = "00000000-0000-0000-0000-000000000001"
    /// Every entry in the community, curated or not.
    public static let allEntriesId = "00000000-0000-0000-0000-000000000002"

    public let categoryId: String
    public var label: String
    public var parentId: String?
    public var itemsCount: Int
    public var subcategoriesCount: Int
    public var icon: URL?
    public var position: Int

    public var id: String { categoryId }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let id = c.nonEmptyString("categoryId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "category without id"))
        }
        categoryId = id
        label = c.string("label") ?? ""
        parentId = c.nonEmptyString("parentCategoryId")
        itemsCount = c.int("itemsCount") ?? 0
        subcategoriesCount = c.int("subcategoriesCount") ?? 0
        icon = c.url("icon") ?? c.media("mediaList").first(where: \.isImage)?.url
        position = c.int("position") ?? 0
    }
}

/// A community's wiki folders, and the "All Entries" view.
public struct WikiCatalog: Sendable, Decodable {
    public var categories: [WikiCategory]
    public var allEntries: WikiCategory?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        categories = c.list("itemCategoryList", of: WikiCategory.self)
        allEntries = c.value("allEntriesItemCategory", WikiCategory.self)
    }

    public var root: WikiCategory? { categories.first { $0.categoryId == WikiCategory.rootId } }

    /// Folders directly inside one, in their order.
    public func children(of id: String) -> [WikiCategory] {
        categories.filter { $0.parentId == id }.sorted { $0.position < $1.position }
    }
}

/// One page of a feed.
public struct PostPage: Sendable, Decodable {
    public var posts: [Post]
    public var nextPageToken: String?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        posts = c.contains(AnyKey("itemList")) ? c.list("itemList", of: Post.self) : c.list("blogList", of: Post.self)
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
