import Foundation

/// A chat bubble skin from the store: a stretchable picture packed in a zip, plus text colours.
public struct ChatBubble: Sendable, Hashable, Decodable {
    public static let defaultId = "85045ed8-b05b-40de-907e-ec886889d086"

    public let bubbleId: String
    public var name: String
    /// The zip with background.png and config.json; nil for the plain built-in bubble.
    public var resourceURL: URL?
    public var version: Int
    /// Text colour ("#RRGGBB").
    public var textColor: String?
    public var linkColor: String?
    /// Padding around the text, in the picture's pixels: top, left, bottom, right.
    public var contentInsets: [Double]
    /// The pixel where the picture stretches.
    public var zoomPoint: [Double]

    public var isCustom: Bool { resourceURL != nil && bubbleId != Self.defaultId }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        guard let id = c.nonEmptyString("bubbleId") else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "bubble without id"))
        }
        bubbleId = id
        name = c.string("name") ?? ""
        resourceURL = c.url("resourceUrl")
        version = c.int("version") ?? 1
        let config = c.object("config")
        textColor = config?.nonEmptyString("color")
        linkColor = config?.nonEmptyString("linkColor")
        contentInsets = config?.value("contentInsets", [Double].self) ?? []
        zoomPoint = config?.value("zoomPoint", [Double].self) ?? []
    }
}
