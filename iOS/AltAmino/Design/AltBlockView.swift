import AltAminoCore
import SwiftUI
import UIKit

/// One AltMark block drawn by the AltBlocks engine (iOS/AltAmino/AltMark/AltBlocks.m): the
/// engine measures and draws it at the width SwiftUI offers, and says what a tap at a point does.
struct AltBlockView: View {
    let node: AABlockNode
    let media: [String: MediaItem]
    var onImage: (URL) -> Void

    @State private var host: BlockHost
    /// Bumped when the block looks different: a section opened, a spoiler shown, a picture arrived.
    @State private var version = 0
    @Environment(\.openURL) private var openURL

    init(node: AABlockNode, media: [String: MediaItem], onImage: @escaping (URL) -> Void) {
        self.node = node
        self.media = media
        self.onImage = onImage
        _host = State(initialValue: BlockHost(media: media))
    }

    var body: some View {
        BlockCanvas(node: node, env: host.env, version: version, onAction: perform)
            .task(id: node.nodeId) { await loadImages() }
    }

    private func perform(_ action: String, from view: UIView) {
        let parts = action.split(separator: ":", maxSplits: 1).map(String.init)
        let kind = parts.first ?? action
        let argument = parts.count > 1 ? parts[1] : ""
        switch kind {
        case "toggle":
            if AABlockToggle(host.env, action) { withAnimation(.snappy) { version += 1 } }
        case "reveal":
            host.flip(action)
            withAnimation(.snappy) { version += 1 }
        case "img":
            if let url = media[argument]?.url { onImage(url) }
        case "link":
            if let url = URL(string: argument) { openURL(url) }
        case "copy":
            UIPasteboard.general.string = argument
            AAToast(view, "\u{1F4CB} ✓")
        case "note":
            AAToast(view, argument)
        default:
            break
        }
    }

    /// Pictures inside the block, one redraw per arrival.
    private func loadImages() async {
        let urls = AABlockImageRefs(node).compactMap { media[$0]?.url }
            .filter { ImagePipeline.shared.cached($0, maxPixel: BlockHost.maxPixel) == nil }
        await withTaskGroup(of: Void.self) { group in
            for url in urls {
                group.addTask { _ = await ImagePipeline.shared.load(url, maxPixel: BlockHost.maxPixel) }
            }
            for await _ in group { version += 1 }
        }
    }
}

/// What the engine needs from the app: pictures by [IMG=key], the page colours, open sections.
final class BlockHost {
    static let maxPixel: CGFloat = 1600
    /// Opened sections and revealed spoilers, kept while the app runs (as in ios-xp).
    /// NSMutableSet is used under objc_sync, as the engine does.
    nonisolated(unsafe) private static let openSections = NSMutableSet()

    let env = AABlockEnv()

    init(media: [String: MediaItem]) {
        env.dark = true // the app is dark: light text, Android's dark block colours
        env.scale = UITraitCollection.current.displayScale
        env.openSections = Self.openSections
        env.imageExists = { media[$0] != nil }
        env.image = { ref in media[ref]?.url.flatMap { ImagePipeline.shared.cached($0, maxPixel: Self.maxPixel) } }
        env.imageSize = { ref in
            guard let image = media[ref]?.url.flatMap({ ImagePipeline.shared.cached($0, maxPixel: Self.maxPixel) }) else { return .zero }
            return CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        }
        env.imageCaption = { ref in media[ref]?.caption.flatMap { $0.isEmpty ? nil : $0 } }
        env.imageIsVideo = { ref in media[ref].map { !$0.isImage } ?? false }
    }

    func flip(_ key: String) {
        let set = Self.openSections
        objc_sync_enter(set)
        defer { objc_sync_exit(set) }
        if set.contains(key) { set.remove(key) } else { set.add(key) }
    }
}

/// The drawn block, sized by the engine.
private struct BlockCanvas: UIViewRepresentable {
    let node: AABlockNode
    let env: AABlockEnv
    let version: Int
    let onAction: (String, UIView) -> Void

    func makeUIView(context: Context) -> BlockCanvasView {
        let view = BlockCanvasView(node: node, env: env)
        view.onAction = onAction
        return view
    }

    func updateUIView(_ view: BlockCanvasView, context: Context) {
        view.onAction = onAction
        view.show(version: version)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: BlockCanvasView, context: Context) -> CGSize? {
        let width = proposal.width.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 320
        return CGSize(width: width, height: view.height(for: width))
    }
}

private final class BlockCanvasView: UIView {
    let node: AABlockNode
    let env: AABlockEnv
    var onAction: ((String, UIView) -> Void)?

    private let imageView = UIImageView()
    private var version = 0
    private var drawn: (width: CGFloat, version: Int)?
    private var measured: [CGFloat: (height: CGFloat, version: Int)] = [:]

    init(node: AABlockNode, env: AABlockEnv) {
        self.node = node
        self.env = env
        super.init(frame: .zero)
        imageView.contentMode = .topLeft
        addSubview(imageView)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        addGestureRecognizer(tap)
        isAccessibilityElement = true
        accessibilityLabel = AAMarkStrip(node.text ?? "")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(version: Int) {
        guard version != self.version else { return }
        self.version = version
        setNeedsLayout()
    }

    func height(for width: CGFloat) -> CGFloat {
        if let hit = measured[width], hit.version == version { return hit.height }
        let height = max(1, ceil(AABlockHeight(node, width, env)))
        measured[width] = (height, version)
        return height
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        guard width > 0 else { return }
        if drawn?.width != width || drawn?.version != version {
            imageView.image = AABlockRender(node, width, env)
            drawn = (width, version)
        }
        imageView.frame = CGRect(origin: .zero, size: imageView.image?.size ?? bounds.size)
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        guard bounds.width > 0, let action = AABlockActionAt(node, bounds.width, env, gesture.location(in: self)) else { return }
        onAction?(action, self)
    }
}
