import CryptoKit
import ImageIO
import SwiftUI
import UIKit

/// Downloads, downsamples and caches remote images.
///
/// - Each URL downloads once at a time, however many views ask for it (a chat shows the same
///   avatar on every message), and every size is cut from that one download.
/// - A size already in memory stands in for a smaller one, so a picture seen on a profile shows
///   at once in the chat.
/// - Downloads are kept on disk by URL whatever the server's cache headers say (Amino's media
///   URLs never change their content), so they're there after a relaunch.
/// - Small images (avatars, icons) use their own connections, so they never wait behind photos.
final class ImagePipeline: @unchecked Sendable {
    static let shared = ImagePipeline()

    private let memory = NSCache<NSString, UIImage>()
    private let media: URLSession
    private let thumbs: URLSession
    private let disk: URL
    private let lock = NSLock()
    /// Sizes held in memory per URL, so a larger one can stand in.
    private var sizes: [URL: Set<Int>] = [:]
    private var downloads: [URL: Task<Data?, Never>] = [:]

    private static let smallImage: CGFloat = 400

    private init() {
        memory.totalCostLimit = 150 * 1024 * 1024
        func session(connections: Int) -> URLSession {
            let config = URLSessionConfiguration.default
            config.urlCache = nil // kept on disk below instead
            config.httpMaximumConnectionsPerHost = connections
            config.timeoutIntervalForRequest = 30
            return URLSession(configuration: config)
        }
        media = session(connections: 6)
        thumbs = session(connections: 6)
        disk = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: disk, withIntermediateDirectories: true)
    }

    private func key(_ url: URL, _ size: Int) -> NSString { "\(url.absoluteString)#\(size)" as NSString }

    func clear() {
        memory.removeAllObjects()
        lock.withLock { sizes.removeAll() }
        try? FileManager.default.removeItem(at: disk)
        try? FileManager.default.createDirectory(at: disk, withIntermediateDirectories: true)
    }

    /// The image at this size, or a larger copy already in memory.
    func cached(_ url: URL, maxPixel: CGFloat) -> UIImage? {
        let wanted = Int(maxPixel)
        if let hit = memory.object(forKey: key(url, wanted)) { return hit }
        let larger = lock.withLock { sizes[url]?.filter { $0 >= wanted }.sorted() ?? [] }
        for size in larger {
            if let hit = memory.object(forKey: key(url, size)) { return hit }
        }
        return nil
    }

    func load(_ url: URL, maxPixel: CGFloat) async -> UIImage? {
        if let hit = cached(url, maxPixel: maxPixel) { return hit }
        guard let data = await data(url, small: maxPixel <= Self.smallImage) else { return nil }
        let image = await Task.detached(priority: .userInitiated) {
            Self.downsample(data, maxPixel: maxPixel)
        }.value
        if let image {
            let size = Int(maxPixel)
            memory.setObject(image, forKey: key(url, size), cost: Int(image.size.width * image.size.height * image.scale * image.scale * 4))
            lock.withLock { _ = sizes[url, default: []].insert(size) }
        }
        return image
    }

    /// The file's bytes: from disk, from a download already running, or downloaded now.
    private func data(_ url: URL, small: Bool) async -> Data? {
        let task: Task<Data?, Never> = lock.withLock {
            if let running = downloads[url] { return running }
            let file = diskFile(url)
            let session = small ? thumbs : media
            let task = Task<Data?, Never>(priority: small ? .userInitiated : .utility) {
                if url.isFileURL { return try? Data(contentsOf: url) }
                if let saved = try? Data(contentsOf: file) { return saved }
                guard let (data, response) = try? await session.data(from: url),
                      (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
                      !data.isEmpty else { return nil }
                try? data.write(to: file, options: .atomic)
                return data
            }
            downloads[url] = task
            return task
        }
        let data = await task.value
        lock.withLock { downloads[url] = nil }
        return data
    }

    private func diskFile(_ url: URL) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return disk.appendingPathComponent(String(digest.prefix(32)))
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
                guard let url, loadedURL != url || image == nil else { return }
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
