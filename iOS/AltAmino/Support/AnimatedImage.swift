import ImageIO
import SwiftUI
import UIKit

/// Shows a remote GIF (or any image) and animates it when it has several frames. Used for stickers.
struct AnimatedImage: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.clipsToBounds = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        guard context.coordinator.url != url else { return }
        context.coordinator.url = url
        view.image = nil
        let url = url
        Task { @MainActor in
            let image = await AnimatedImageCache.shared.image(for: url)
            if context.coordinator.url == url { view.image = image }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator { var url: URL? }
}

/// Decoded stickers, animated ones included.
actor AnimatedImageCache {
    static let shared = AnimatedImageCache()
    private var cache: [URL: UIImage] = [:]
    private var order: [URL] = []

    func image(for url: URL) async -> UIImage? {
        if let hit = cache[url] { return hit }
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        let image = Self.decode(data, maxPixel: 360)
        if let image {
            cache[url] = image
            order.append(url)
            if order.count > 120 { cache[order.removeFirst()] = nil }
        }
        return image
    }

    /// Decodes a still or animated image (GIF, WebP, APNG); animated ones keep their frame timing.
    static func decode(_ data: Data, maxPixel: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return UIImage(data: data) }
        let count = CGImageSourceGetCount(source)
        let thumb: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard count > 1 else {
            return CGImageSourceCreateThumbnailAtIndex(source, 0, thumb as CFDictionary).map { UIImage(cgImage: $0) }
        }
        var frames: [UIImage] = []
        var duration: Double = 0
        for i in 0..<min(count, 150) {
            guard let cg = CGImageSourceCreateThumbnailAtIndex(source, i, thumb as CFDictionary) else { continue }
            frames.append(UIImage(cgImage: cg))
            let props = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any]
            let delay = Self.delay(props)
            duration += delay < 0.02 ? 0.1 : delay
        }
        return UIImage.animatedImage(with: frames, duration: duration)
    }

    private static func delay(_ props: [CFString: Any]?) -> Double {
        let keys: [(CFString, CFString, CFString)] = [
            (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime),
            (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPUnclampedDelayTime, kCGImagePropertyWebPDelayTime),
            (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime, kCGImagePropertyAPNGDelayTime),
        ]
        for (dict, unclamped, clamped) in keys {
            if let d = props?[dict] as? [CFString: Any], let value = (d[unclamped] as? Double) ?? (d[clamped] as? Double) {
                return value
            }
        }
        return 0.1
    }
}

/// Shows an already decoded image, animating it when it has frames.
struct UIImageDisplay: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        if view.image !== image { view.image = image }
    }
}
