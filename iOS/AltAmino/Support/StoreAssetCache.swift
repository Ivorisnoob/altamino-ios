import AltAminoCore
import Foundation

/// The zips behind store items (avatar frames, chat bubbles), kept in Caches so each one is
/// downloaded once per version and survives relaunches.
enum StoreAssetCache {
    private static let folder: URL = {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("store-assets", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    /// The zip for `key` (an item id plus version), from disk or downloaded from `url`.
    static func zip(_ url: URL, key: String) async -> ZipReader? {
        let file = folder.appendingPathComponent(key + ".zip")
        if let data = try? Data(contentsOf: file), let zip = try? ZipReader(data) { return zip }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
              let zip = try? ZipReader(data) else { return nil }
        try? data.write(to: file, options: .atomic)
        return zip
    }
}
