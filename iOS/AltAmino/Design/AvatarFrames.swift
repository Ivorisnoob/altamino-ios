import AltAminoCore
import SwiftUI
import UIKit

/// A downloaded avatar frame, ready to draw.
struct LoadedAvatarFrame {
    let image: UIImage
    /// The ring around the avatar while this frame is worn (config.json userIconBorderColor).
    let borderColor: Color?
}

/// Downloads avatar frame zips once (kept in Caches), reads their config.json and decodes the image.
@MainActor
@Observable
final class AvatarFrames {
    static let shared = AvatarFrames()

    private(set) var frames: [String: LoadedAvatarFrame] = [:]
    @ObservationIgnored private var attempted: Set<String> = []

    private static let folder: URL = {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("avatar-frames", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    private static func key(_ frame: UserProfile.AvatarFrame) -> String { "\(frame.frameId)-v\(frame.version)" }

    func frame(_ frame: UserProfile.AvatarFrame?) -> LoadedAvatarFrame? {
        guard let frame else { return nil }
        return frames[Self.key(frame)]
    }

    func load(_ frame: UserProfile.AvatarFrame?) async {
        guard let frame else { return }
        let key = Self.key(frame)
        guard frames[key] == nil, !attempted.contains(key) else { return }
        attempted.insert(key)
        let file = Self.folder.appendingPathComponent(key + ".zip")
        let remote = frame.resourceURL
        let loaded = await Task.detached(priority: .utility) { () -> LoadedAvatarFrame? in
            var data = try? Data(contentsOf: file)
            if data == nil {
                guard let (fresh, _) = try? await URLSession.shared.data(from: remote) else { return nil }
                try? fresh.write(to: file)
                data = fresh
            }
            guard let data, let zip = try? ZipReader(data) else { return nil }
            let config = zip.file(endingWith: "config.json")
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            let path = (config["avatarFramePath"] as? String) ?? "frame.png"
            guard let imageData = zip.file(endingWith: path),
                  let image = AnimatedImageCache.decode(imageData, maxPixel: 420) else { return nil }
            let border = (config["userIconBorderColor"] as? String).flatMap { $0.hasPrefix("#") ? Color(hex: $0) : nil }
            return LoadedAvatarFrame(image: image, borderColor: border)
        }.value
        if let loaded {
            frames[key] = loaded
        } else {
            attempted.remove(key)
            DebugLog.log("frame", "couldn't load \(frame.frameId.prefix(8)) v\(frame.version)")
        }
    }
}
