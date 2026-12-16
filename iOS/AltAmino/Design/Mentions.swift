import AltAminoCore
import SwiftUI
import UIKit

/// Draws @mentions in message text: bold, in the accent colour, without Amino's direction marks,
/// and linked to the person's profile when the message says who they are.
enum MentionStyle {
    static func contains(_ text: String) -> Bool { !Mention.find(in: text).isEmpty }

    /// For AltMark-rendered text. uids are the message's mentionedArray, in order.
    static func apply(to text: NSMutableAttributedString, uids: [String], ndcId: Int, color: UIColor, size: CGFloat) {
        let string = text.string
        let found = Mention.find(in: string)
        guard !found.isEmpty else { return }
        // Backwards, so earlier ranges stay valid as the marks are removed.
        for (index, mention) in found.enumerated().reversed() {
            let range = NSRange(mention.range, in: string)
            var attributes = text.attributes(at: range.location, effectiveRange: nil)
            attributes[.font] = UIFont.systemFont(ofSize: size, weight: .bold)
            attributes[.foregroundColor] = color
            if index < uids.count, let url = profileURL(uids[index], ndcId: ndcId) { attributes[.link] = url }
            text.replaceCharacters(in: range, with: NSAttributedString(string: "@" + mention.name, attributes: attributes))
        }
    }

    /// For plain text drawn by SwiftUI.
    static func apply(to text: AttributedString, uids: [String], ndcId: Int, color: Color) -> AttributedString {
        var out = text
        var index = 0
        var cursor = out.startIndex
        while let start = out[cursor...].range(of: Mention.open)?.lowerBound,
              let end = out[start...].range(of: Mention.close) {
            var name = AttributedString("@" + String(out[out.index(start, offsetByCharacters: Mention.open.count)..<end.lowerBound].characters))
            name.font = .body.bold()
            name.foregroundColor = color
            if index < uids.count { name.link = profileURL(uids[index], ndcId: ndcId) }
            out.replaceSubrange(start..<end.upperBound, with: name)
            cursor = out.index(start, offsetByCharacters: name.characters.count)
            index += 1
        }
        return out
    }

    private static func profileURL(_ uid: String, ndcId: Int) -> URL? {
        URL(string: "ndc://\(ndcId > 0 ? "x\(ndcId)" : "g")/user-profile/\(uid)")
    }
}
