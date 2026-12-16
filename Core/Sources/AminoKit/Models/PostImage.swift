import Foundation

/// A picture for a new post: JPEG data and the key the text uses to place it ([IMG=key]).
public struct PostImage: Sendable, Hashable {
    public let key: String
    public let jpeg: Data

    public init(key: String = PostImage.newKey(), jpeg: Data) {
        self.key = key
        self.jpeg = jpeg
    }

    public static func newKey() -> String {
        "img" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8).lowercased()
    }

    /// The line that places it in the text.
    public var tag: String { "[IMG=\(key)]" }
}
