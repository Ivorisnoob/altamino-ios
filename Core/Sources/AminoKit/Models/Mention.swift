import Foundation

/// An @mention in chat text. Amino wraps the name in direction marks, "\u{200E}\u{200F}@Name\u{202C}\u{202D}",
/// so clients can find it again; the message's mentionedArray holds the uids in the same order.
public enum Mention {
    public static let open = "\u{200E}\u{200F}@"
    public static let close = "\u{202C}\u{202D}"

    /// The text that mentions someone.
    public static func tag(_ nickname: String) -> String { open + nickname + close }

    /// Each mention in the text, in order: its range (marks included) and the name.
    public static func find(in text: String) -> [(range: Range<String.Index>, name: String)] {
        var found: [(Range<String.Index>, String)] = []
        var cursor = text.startIndex
        while let start = text.range(of: open, range: cursor..<text.endIndex),
              let end = text.range(of: close, range: start.upperBound..<text.endIndex) {
            found.append((start.lowerBound..<end.upperBound, String(text[start.upperBound..<end.lowerBound])))
            cursor = end.upperBound
        }
        return found
    }

    /// The uids of the people still mentioned in text, for names picked from the list.
    public static func uids(in text: String, picked: [String: String]) -> [String] {
        var seen = Set<String>()
        return find(in: text).compactMap { picked[$0.name] }.filter { seen.insert($0).inserted }
    }
}
