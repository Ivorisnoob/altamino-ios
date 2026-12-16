import AltAminoCore
import Observation
import SwiftUI
import UIKit

/// A ready-to-draw chat bubble skin.
struct BubbleSkin {
    let image: UIImage
    /// Where the picture stretches, in points.
    let capInsets: EdgeInsets
    /// Padding around the message, in points.
    let contentInsets: EdgeInsets
    let textColor: Color
    let textIsLight: Bool

    /// The same skin for the other side of the chat.
    var mirrored: BubbleSkin {
        BubbleSkin(
            image: image.withHorizontallyFlippedOrientation(),
            capInsets: EdgeInsets(top: capInsets.top, leading: capInsets.trailing, bottom: capInsets.bottom, trailing: capInsets.leading),
            contentInsets: EdgeInsets(top: contentInsets.top, leading: contentInsets.trailing, bottom: contentInsets.bottom, trailing: contentInsets.leading),
            textColor: textColor,
            textIsLight: textIsLight
        )
    }

    /// The smallest content size that doesn't squash the picture.
    var minContentSize: CGSize {
        CGSize(width: max(0, image.size.width - contentInsets.leading - contentInsets.trailing),
               height: max(0, image.size.height - contentInsets.top - contentInsets.bottom))
    }
}

/// Downloads and caches people's chat bubble skins. Rows read `skins` and redraw when one arrives.
@MainActor
@Observable
final class BubbleSkins {
    static let shared = BubbleSkins()

    private(set) var skins: [String: BubbleSkin] = [:]
    @ObservationIgnored private var attempted: Set<String> = []
    @ObservationIgnored var client: AminoClient?

    func skin(_ id: String?) -> BubbleSkin? {
        guard let id else { return nil }
        return skins[id]
    }

    /// Loads a skin by id (a message's bubbleId): asks the server what the bubble is first.
    func load(_ id: String?) async {
        guard let id, id != ChatBubble.defaultId, skins[id] == nil, !attempted.contains(id), let client else { return }
        attempted.insert(id)
        guard let bubble = try? await client.chatBubble(id) else { attempted.remove(id); return }
        await build(bubble)
    }

    /// Loads a skin when the bubble is already known (store items).
    func load(_ bubble: ChatBubble) async {
        guard skins[bubble.bubbleId] == nil, !attempted.contains(bubble.bubbleId) else { return }
        attempted.insert(bubble.bubbleId)
        await build(bubble)
    }

    private func build(_ bubble: ChatBubble) async {
        let id = bubble.bubbleId
        guard bubble.isCustom, let url = bubble.resourceURL else { return }
        let skin = await Task.detached(priority: .utility) { () -> BubbleSkin? in
            guard let zip = await StoreAssetCache.zip(url, key: "bubble-\(id)-v\(bubble.version)"),
                  let png = zip.file(endingWith: "background.png"),
                  let image = UIImage(data: png, scale: 2) else { return nil }
            return Self.makeSkin(image: image, bubble: bubble)
        }.value
        if let skin { skins[id] = skin } else { attempted.remove(id) }
    }

    nonisolated private static func makeSkin(image: UIImage, bubble: ChatBubble) -> BubbleSkin {
        let scale: CGFloat = 2
        let size = image.size // points
        let zoom = bubble.zoomPoint.count == 2
            ? CGPoint(x: bubble.zoomPoint[0] / scale, y: bubble.zoomPoint[1] / scale)
            : CGPoint(x: size.width / 2, y: size.height / 2)
        let cap = EdgeInsets(top: zoom.y, leading: zoom.x,
                             bottom: max(0, size.height - zoom.y - 1 / scale), trailing: max(0, size.width - zoom.x - 1 / scale))
        let i = bubble.contentInsets.map { CGFloat($0) / scale }
        let content = i.count == 4
            ? EdgeInsets(top: i[0], leading: i[1], bottom: i[2], trailing: i[3])
            : EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14)
        let hex = bubble.textColor ?? "#000000"
        return BubbleSkin(image: image, capInsets: cap, contentInsets: content,
                          textColor: Color(hex: hex), textIsLight: Self.isLight(hex))
    }

    nonisolated private static func isLight(_ hex: String) -> Bool {
        var value = hex
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count >= 6, let int = UInt64(value.prefix(6), radix: 16) else { return false }
        let r = Double((int >> 16) & 0xFF), g = Double((int >> 8) & 0xFF), b = Double(int & 0xFF)
        return (0.299 * r + 0.587 * g + 0.114 * b) / 255 > 0.6
    }
}

/// A chat bubble around any content: a store skin when there is one, else the plain bubble with
/// a tail. Shared by chat rows and the store's previews.
struct ChatBubbleShell<Content: View>: View {
    let skin: BubbleSkin?
    let isMine: Bool
    var showsTail = true
    @ViewBuilder let content: Content

    var body: some View {
        if let skin {
            content
                .frame(minWidth: skin.minContentSize.width, minHeight: skin.minContentSize.height, alignment: .leading)
                .padding(skin.contentInsets)
                .background(Image(uiImage: skin.image).resizable(capInsets: skin.capInsets, resizingMode: .stretch))
        } else {
            content
                .padding(.vertical, 9)
                .padding(.horizontal, 13)
                .padding(isMine ? .trailing : .leading, BubbleShape.tailWidth)
                .background(
                    BubbleShape(tail: showsTail, tailOnRight: isMine)
                        .fill(isMine ? Theme.ownBubble : Theme.otherBubble)
                        .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                )
        }
    }
}
