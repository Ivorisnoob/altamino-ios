import Foundation
import SwiftUI

/// Finds the links in user text: web links, plus ndc:// deep links that a data detector skips.
/// Both text paths use it (plain SwiftUI Text and AltMark), so every link is found the same way.
enum LinkDetector {
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    private static let deepLink = try? NSRegularExpression(pattern: #"ndc://[A-Za-z0-9/_\-.]+"#)

    /// Ranges (UTF-16) and the URL behind each, in text order.
    static func links(in text: String) -> [(range: NSRange, url: URL)] {
        guard text.count < 8000 else { return [] }
        let whole = NSRange(location: 0, length: (text as NSString).length)
        var found: [(NSRange, URL)] = []
        if text.contains("ndc://"), let deepLink {
            for match in deepLink.matches(in: text, range: whole) {
                if let url = URL(string: (text as NSString).substring(with: match.range)) { found.append((match.range, url)) }
            }
        }
        if let detector {
            for match in detector.matches(in: text, range: whole) {
                guard let url = match.url, url.scheme?.hasPrefix("http") == true,
                      !found.contains(where: { NSIntersectionRange($0.0, match.range).length > 0 }) else { continue }
                found.append((match.range, url))
            }
        }
        return found.sorted { $0.0.location < $1.0.location }
    }

    /// Text with its links tappable and underlined.
    static func attributed(_ text: String) -> AttributedString {
        var result = AttributedString(text)
        for (range, url) in links(in: text) {
            guard let swiftRange = Range(range, in: text),
                  let lower = AttributedString.Index(swiftRange.lowerBound, within: result),
                  let upper = AttributedString.Index(swiftRange.upperBound, within: result) else { continue }
            result[lower..<upper].link = url
            result[lower..<upper].underlineStyle = .single
        }
        return result
    }

    /// Adds .link to links in already-styled text that don't have one yet (AltMark output).
    static func addLinks(to text: NSMutableAttributedString) {
        for (range, url) in links(in: text.string) {
            guard text.attribute(.link, at: range.location, effectiveRange: nil) == nil else { continue }
            text.addAttribute(.link, value: url, range: range)
            text.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
        }
    }
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}
