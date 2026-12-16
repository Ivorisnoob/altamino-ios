import AltAminoCore
import SwiftUI
import UIKit

/// AltMark, AltAmino's text formatting, through the renderer ported to iOS in ios-xp
/// (iOS/AltAmino/AltMark). Raw markup stays as it is everywhere else; only display changes.
enum AltMark {
    /// Text without any tags, for previews, notifications and reply quotes.
    static func plain(_ raw: String) -> String {
        var text: String = raw.contains("[") ? (AAMarkStrip(raw) ?? raw) : raw
        if text.contains("|"), let inlineLink {
            text = inlineLink.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1")
        }
        return text.contains(Mention.open) ? text.replacingOccurrences(of: Mention.open, with: "@").replacingOccurrences(of: Mention.close, with: "") : text
    }

    static let actionKey = NSAttributedString.Key("AABlockAction")

    /// [label|url], shown as the label (the renderer makes it a link).
    private static let inlineLink = try? NSRegularExpression(pattern: #"\[([^\[\]|\n]+)\|((?:https?|ndc)://[^\[\]\s|]+)\]"#)

    // NSCache is thread-safe.
    nonisolated(unsafe) private static let cache: NSCache<NSString, NSAttributedString> = {
        let cache = NSCache<NSString, NSAttributedString>()
        cache.countLimit = 300
        return cache
    }()

    /// Inline AltMark, the old [BCIUS] line markers, links, and the tap effects (spoiler, secret,
    /// note, copy). Links become real links so a text view can open them.
    static func render(_ raw: String, font: UIFont, color: UIColor, mentions: Mentions = .none) -> NSAttributedString {
        let key = "\(font.fontName)|\(font.pointSize)|\(color.description)|\(mentions.key)|\(raw)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let out = NSMutableAttributedString(attributedString: AABlockDefaultText(raw, font, color))
        out.enumerateAttribute(actionKey, in: NSRange(location: 0, length: out.length)) { value, range, _ in
            guard let action = value as? String, action.hasPrefix("link:"),
                  let url = URL(string: String(action.dropFirst(5))) else { return }
            out.addAttribute(.link, value: url, range: range)
            out.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
        }
        LinkDetector.addLinks(to: out) // bare URLs and ndc:// links in the text
        MentionStyle.apply(to: out, uids: mentions.uids, ndcId: mentions.ndcId, color: color, size: font.pointSize)
        cache.setObject(out, forKey: key)
        return out
    }
}

/// Who a message's @mentions point at (its mentionedArray), so they can open profiles.
struct Mentions: Equatable {
    var uids: [String] = []
    var ndcId = 0

    static let none = Mentions()
    var key: String { "\(ndcId):" + uids.joined(separator: ",") }
}

/// Text that may carry AltMark. Without any "[" it stays a light SwiftUI Text; with markup it
/// becomes a text view that draws AltMark's effects and handles its taps.
struct MarkText: View {
    let raw: String
    var size: CGFloat = 16
    var weight: UIFont.Weight = .regular
    var color: Color = .white
    /// Shrink to the text's width (chat bubbles); otherwise fill the offered width.
    var hugs = false
    var selectable = false
    var lineLimit = 0
    var mentions: Mentions = .none

    @Environment(\.openURL) private var openURL

    var body: some View {
        if raw.contains("[") {
            MarkTextView(
                text: AltMark.render(raw, font: .systemFont(ofSize: size, weight: weight), color: UIColor(color), mentions: mentions),
                hugs: hugs, selectable: selectable, lineLimit: lineLimit, open: { openURL($0) }
            )
        } else if selectable {
            plain.textSelection(.enabled)
        } else {
            plain
        }
    }

    private var plain: some View {
        Text(MentionStyle.contains(raw)
             ? MentionStyle.apply(to: LinkDetector.attributed(raw), uids: mentions.uids, ndcId: mentions.ndcId, color: color)
             : LinkDetector.attributed(raw))
            .font(.system(size: size, weight: Font.Weight(weight)))
            .foregroundStyle(color)
            .tint(color)
            .lineLimit(lineLimit > 0 ? lineLimit : nil)
            .frame(maxWidth: hugs ? nil : .infinity, alignment: .leading)
    }
}

private extension Font.Weight {
    init(_ weight: UIFont.Weight) {
        switch weight {
        case .bold: self = .bold
        case .semibold: self = .semibold
        case .medium: self = .medium
        case .heavy: self = .heavy
        default: self = .regular
        }
    }
}

/// A TextKit 1 text view (AltMark's effects are drawn by its layout manager) sized to its text.
struct MarkTextView: UIViewRepresentable {
    let text: NSAttributedString
    var hugs = false
    var selectable = false
    var lineLimit = 0
    var open: (URL) -> Void

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView(usingTextLayoutManager: false)
        view.isEditable = false
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.clipsToBounds = false // glows and shadows reach past the glyphs
        view.linkTextAttributes = [:] // AltMark colours links itself
        view.delegate = context.coordinator
        view.layoutManager.delegate = AAInvisiblesHider() // invisible characters stay invisible
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.open = open
        view.isSelectable = selectable
        view.textContainer.maximumNumberOfLines = lineLimit
        view.textContainer.lineBreakMode = lineLimit > 0 ? .byTruncatingTail : .byWordWrapping
        if view.attributedText !== text, view.attributedText != text {
            let fx = AAFxNeeded(text)
            view.attributedText = text
            if fx { AAFxInstall(view) }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: UITextView, context: Context) -> CGSize? {
        // No width offered means "your ideal size": the text laid out without wrapping.
        let offered = proposal.width.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let container = view.textContainer
        let saved = container.size
        container.size = CGSize(width: offered ?? 10_000, height: .greatestFiniteMagnitude)
        view.layoutManager.ensureLayout(for: container)
        let used = view.layoutManager.usedRect(for: container)
        container.size = saved
        guard let offered else { return CGSize(width: ceil(used.width), height: ceil(used.height)) }
        return CGSize(width: hugs ? min(offered, ceil(used.width)) : offered, height: ceil(used.height))
    }

    func makeCoordinator() -> Coordinator { Coordinator(open: open) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var open: (URL) -> Void
        init(open: @escaping (URL) -> Void) { self.open = open }

        // Selectable views: link taps go through the app instead of straight to Safari.
        func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction) -> UIAction? {
            if case .link(let url) = textItem.content {
                return UIAction { [weak self] _ in self?.open(url) }
            }
            return defaultAction
        }

        // Non-selectable views (chat bubbles) don't track links themselves.
        @objc func tapped(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? UITextView, !view.isSelectable else { return }
            var point = gesture.location(in: view)
            point.x -= view.textContainerInset.left
            point.y -= view.textContainerInset.top
            let layout = view.layoutManager
            let glyph = layout.glyphIndex(for: point, in: view.textContainer)
            guard layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: view.textContainer).contains(point) else { return }
            let index = layout.characterIndexForGlyph(at: glyph)
            guard index < view.textStorage.length,
                  let url = view.textStorage.attribute(.link, at: index, effectiveRange: nil) as? URL else { return }
            open(url)
        }
    }
}
