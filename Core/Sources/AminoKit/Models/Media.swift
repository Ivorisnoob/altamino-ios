import Foundation

/// One entry of an Amino media list: [type, url, caption, ...]. Type 100 is an image, 103 a YouTube video.
public struct MediaItem: Sendable, Hashable, Decodable {
    public var type: Int
    public var url: URL?
    public var caption: String?
    /// The name posts use to place it in their text: [IMG=key].
    public var key: String?

    public init(type: Int = 100, url: URL?, caption: String? = nil, key: String? = nil) {
        self.type = type
        self.url = url
        self.caption = caption
        self.key = key
    }

    public init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var items: [JSONValue] = []
        while !container.isAtEnd { items.append(try container.decode(JSONValue.self)) }
        type = items.first?.int ?? 100
        url = items.count > 1 ? items[1].string.flatMap { $0.isEmpty ? nil : URL(string: $0) } : nil
        caption = items.count > 2 ? items[2].string : nil
        key = items.count > 3 ? items[3].string : nil
    }

    public var isImage: Bool { type == 100 }

    /// The [type, url, caption, key] form the server takes in a mediaList.
    public var json: JSONValue {
        [.int(type), url.map { .string($0.absoluteString) } ?? .null, caption.map(JSONValue.string) ?? .null, key.map(JSONValue.string) ?? .null]
    }
}
