import Foundation

public struct Community: Sendable, Hashable, Identifiable, Decodable {
    public let ndcId: Int
    public var name: String
    public var icon: URL?
    public var tagline: String
    public var membersCount: Int
    /// The community's accent colour as "#RRGGBB", when it has one.
    public var themeColor: String?
    public var cover: URL?
    public var link: URL?
    /// The front page tabs and side menu. Only the full community info has them.
    public var layout: CommunityLayout?

    public var id: Int { ndcId }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let ndcId = c.int("ndcId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "community without ndcId"))
        }
        self.ndcId = ndcId
        name = c.string("name") ?? ""
        icon = c.url("icon")
        tagline = c.string("tagline") ?? ""
        membersCount = c.int("membersCount") ?? 0
        themeColor = c.object("themePack")?.nonEmptyString("themeColor")
        cover = c.media("promotionalMediaList").first { $0.url != nil }?.url
            ?? c.object("launchPage")?.media("mediaList").first { $0.url != nil }?.url
        link = c.url("link")
        layout = c.object("configuration").map(CommunityLayout.init(configuration:))
    }

    public static func == (a: Self, b: Self) -> Bool {
        a.ndcId == b.ndcId && a.name == b.name && a.icon == b.icon && a.themeColor == b.themeColor && a.cover == b.cover
    }
    public func hash(into h: inout Hasher) { h.combine(ndcId) }
}
