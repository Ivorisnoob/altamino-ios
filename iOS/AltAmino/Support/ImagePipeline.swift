import ImageIO
import SwiftUI
import UIKit

/// Downloads, downsamples and caches remote images.
final class ImagePipeline: @unchecked Sendable {
    static let shared = ImagePipeline()

    private let memory = NSCache<NSString, UIImage>()
    private let session: URLSession

    private init() {
        memory.totalCostLimit = 150 * 1024 * 1024
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 32 << 20, diskCapacity: 512 << 20)
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.httpMaximumConnectionsPerHost = 8
        session = URLSession(configuration: config)
    }

    private func key(_ url: URL, _ maxPixel: CGFloat) -> NSString {
        "\(url.absoluteString)#\(Int(maxPixel))" as NSString
    }

    func clear() {
        memory.removeAllObjects()
        session.configuration.urlCache?.removeAllCachedResponses()
    }

    func cached(_ url: URL, maxPixel: CGFloat) -> UIImage? {
        memory.object(forKey: key(url, maxPixel))
    }

    func load(_ url: URL, maxPixel: CGFloat) async -> UIImage? {
        if let hit = cached(url, maxPixel: maxPixel) { return hit }
        guard let (data, _) = try? await session.data(from: url) else { return nil }
        let image = await Task.detached(priority: .userInitiated) {
            Self.downsample(data, maxPixel: maxPixel)
        }.value
        if let image {
            let cost = Int(image.size.width * image.size.height * 4)
            memory.setObject(image, forKey: key(url, maxPixel), cost: cost)
        }
        return image
    }

    private static func downsample(_ data: Data, maxPixel: CGFloat) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as [CFString: Any] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// A remote image that fills (or fits) whatever frame it is given.
struct RemoteImage: View {
    let url: URL?
    var maxPixel: CGFloat
    var mode: ContentMode
    @State private var image: UIImage?
    @State private var loadedURL: URL?

    init(url: URL?, maxPixel: CGFloat = 600, mode: ContentMode = .fill) {
        self.url = url
        self.maxPixel = maxPixel
        self.mode = mode
        let hit = url.flatMap { ImagePipeline.shared.cached($0, maxPixel: maxPixel) }
        _image = State(initialValue: hit)
        _loadedURL = State(initialValue: hit == nil ? nil : url)
    }

    var body: some View {
        Color.clear
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: mode)
                        .transition(.opacity)
                } else {
                    Rectangle().fill(.white.opacity(0.06))
                }
            }
            .clipped()
            .task(id: url) {
                guard let url, loadedURL != url else { return }
                let loaded = await ImagePipeline.shared.load(url, maxPixel: maxPixel)
                loadedURL = url
                withAnimation(.easeOut(duration: 0.25)) { image = loaded }
            }
    }
}

/// A remote image shown at its own aspect ratio (post bodies).
struct AspectImage: View {
    let url: URL
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Rectangle().fill(.white.opacity(0.06)).aspectRatio(4.0 / 3.0, contentMode: .fit)
            }
        }
        .task(id: url) {
            image = await ImagePipeline.shared.load(url, maxPixel: 1600)
        }
    }
}
