import AltAminoCore
import SwiftUI

/// Long-form AltAmino text: posts, wikis, bios. Splits the content once into AltMark text runs,
/// [IMG=key] pictures on their own line, and AltMark blocks ([BOX], [TABLE], [COLS], [COLLAPSE]...),
/// and shows each piece with its own view.
struct RichContent: View {
    let raw: String
    var media: [MediaItem] = []
    var size: CGFloat = 16
    var onImage: (URL) -> Void = { _ in }

    enum Piece {
        case text(String)
        case image(String)
        case block(AABlockNode)
    }

    var body: some View {
        let byKey = RichContent.mediaByKey(media)
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(RichContent.pieces(raw).enumerated()), id: \.offset) { _, piece in
                switch piece {
                case .text(let text):
                    MarkText(raw: text, size: size, selectable: true)
                case .image(let key):
                    if let url = byKey[key]?.url { picture(url) }
                case .block(let node):
                    AltBlockView(node: node, media: byKey, onImage: onImage)
                }
            }
        }
    }

    private func picture(_ url: URL) -> some View {
        AspectImage(url: url)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.vertical, 4)
            .onTapGesture { onImage(url) }
    }

    // MARK: Splitting

    static func mediaByKey(_ media: [MediaItem]) -> [String: MediaItem] {
        Dictionary(media.compactMap { item in item.key.map { ($0, item) } }, uniquingKeysWith: { first, _ in first })
    }

    /// Blocks first (the engine also handles the hugging newlines like Android), then [IMG] lines
    /// in the text between them.
    static func pieces(_ content: String) -> [Piece] {
        let split: [Any] = content.contains("[") ? AABlocksSplit(content) : [content]
        var out: [Piece] = []
        for part in split {
            if let node = part as? AABlockNode {
                out.append(.block(node))
            } else if let text = part as? String {
                out += textPieces(text)
            }
        }
        return out
    }

    /// Every [IMG=key] shown in the content, in a block or on its own line, so the media list
    /// under a post doesn't repeat them.
    static func placedImageKeys(_ content: String) -> Set<String> {
        var keys = Set<String>()
        for piece in pieces(content) {
            switch piece {
            case .image(let key): keys.insert(key)
            case .block(let node): keys.formUnion(AABlockImageRefs(node))
            case .text: break
            }
        }
        return keys
    }

    private static func textPieces(_ text: String) -> [Piece] {
        var out: [Piece] = []
        var run: [String] = []
        for line in text.components(separatedBy: "\n") {
            if let key = imageKey(line) {
                if !run.isEmpty { out.append(.text(run.joined(separator: "\n"))); run = [] }
                out.append(.image(key))
            } else {
                run.append(line)
            }
        }
        if !run.isEmpty { out.append(.text(run.joined(separator: "\n"))) }
        return out
    }

    /// The key of a line that is only "[IMG=key]".
    private static func imageKey(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.count > 6, trimmed.uppercased().hasPrefix("[IMG="), trimmed.hasSuffix("]") else { return nil }
        return String(trimmed.dropFirst(5).dropLast())
    }
}
