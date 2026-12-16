import SwiftUI

/// Message text with web links made tappable.
struct LinkedText: View {
    let text: String
    let color: Color

    var body: some View {
        Text(Self.attributed(text, color: color))
            .font(.system(size: 16))
            .foregroundStyle(color)
            .tint(color == .white ? Color(hex: "#DDE9FF") : Color(hex: "#1F6FEB"))
    }

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    static func attributed(_ text: String, color: Color) -> AttributedString {
        var result = AttributedString(text)
        guard let detector, text.count < 4000 else { return result }
        let ns = text as NSString
        for match in detector.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let url = match.url, let range = Range(match.range, in: text),
                  let lower = AttributedString.Index(range.lowerBound, within: result),
                  let upper = AttributedString.Index(range.upperBound, within: result) else { continue }
            result[lower..<upper].link = url
            result[lower..<upper].underlineStyle = .single
        }
        return result
    }
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}
