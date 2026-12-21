import AminoKit
import Foundation

/// Unsent writing, kept on disk so closing a screen or the app doesn't lose it: posts (with
/// their pictures), bios and chat messages, each under its own key.
public struct Draft: Codable, Sendable, Equatable {
    public var title: String
    public var text: String
    /// Keys of the pictures saved with it, in order.
    public var imageKeys: [String]
    public var savedAt: Date
    /// Wiki drafts only: the detail rows and background colour.
    public var wikiProps: [WikiProperty]?
    public var backgroundColor: String?

    public init(title: String = "", text: String = "", imageKeys: [String] = [], savedAt: Date = .now) {
        self.title = title
        self.text = text
        self.imageKeys = imageKeys
        self.savedAt = savedAt
    }

    public var isEmpty: Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && imageKeys.isEmpty
            && !(wikiProps ?? []).contains { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            && backgroundColor == nil
    }
}

public enum Drafts {
    public static func post(ndcId: Int) -> String { "post-x\(ndcId)" }
    public static func wiki(ndcId: Int) -> String { "wiki-x\(ndcId)" }
    public static func bio(ndcId: Int) -> String { "bio-x\(ndcId)" }
    public static func chat(ndcId: Int, threadId: String) -> String { "chat-x\(ndcId)-\(threadId)" }

    private static let root: URL = {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("drafts", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    private static func folder(_ key: String) -> URL { root.appendingPathComponent(key, isDirectory: true) }
    private static func file(_ key: String) -> URL { folder(key).appendingPathComponent("draft.json") }

    public static func load(_ key: String) -> Draft? {
        guard let data = try? Data(contentsOf: file(key)) else { return nil }
        return try? JSONDecoder().decode(Draft.self, from: data)
    }

    /// The pictures saved with a draft.
    public static func images(_ key: String, for draft: Draft) -> [PostImage] {
        draft.imageKeys.compactMap { imageKey in
            (try? Data(contentsOf: folder(key).appendingPathComponent(imageKey + ".jpg"))).map { PostImage(key: imageKey, jpeg: $0) }
        }
    }

    /// Saves it (an empty draft deletes). Pictures already on disk aren't written again.
    public static func save(_ draft: Draft, images: [PostImage] = [], key: String) {
        guard !draft.isEmpty else { delete(key); return }
        let dir = folder(key)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let keep = Set(images.map { $0.key + ".jpg" } + ["draft.json"])
        for image in images {
            let url = dir.appendingPathComponent(image.key + ".jpg")
            if !FileManager.default.fileExists(atPath: url.path) { try? image.jpeg.write(to: url, options: .atomic) }
        }
        for name in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] where !keep.contains(name) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(name))
        }
        var saved = draft
        saved.imageKeys = images.map(\.key)
        saved.savedAt = .now
        if let data = try? JSONEncoder().encode(saved) { try? data.write(to: file(key), options: .atomic) }
    }

    public static func delete(_ key: String) {
        try? FileManager.default.removeItem(at: folder(key))
    }
}
