import Foundation

/// Where an Amino link leads. Parses ndc:// deep links directly; share links
/// (altamino.top/p/…, aminoapps.com/…) need the server's link-resolution first.
public enum AppLink: Sendable, Hashable {
    case user(uid: String, ndcId: Int)
    case post(postId: String, ndcId: Int)
    case wiki(itemId: String, ndcId: Int)
    case chat(threadId: String, ndcId: Int)
    case community(ndcId: Int)

    /// Hosts whose links are AltAmino share links.
    public static let shareHosts: Set<String> = ["altamino.top", "www.altamino.top", "aminoapps.com", "www.aminoapps.com"]

    public static func isShareLink(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased(), shareHosts.contains(host) else { return false }
        return url.pathComponents.count >= 3 // "/", type, code
    }

    /// An ndc:// link or a link path such as "x56/user-profile/<uid>".
    public init?(_ url: URL) {
        guard url.scheme?.lowercased() == "ndc" else { return nil }
        self.init(path: ([url.host ?? ""] + url.pathComponents.filter { $0 != "/" }).joined(separator: "/"))
    }

    public init?(path: String) {
        var parts = path.split(separator: "/").map(String.init)
        var ndcId = 0
        if let first = parts.first {
            if first == "g" { parts.removeFirst() }
            else if first.hasPrefix("x"), let id = Int(first.dropFirst()) { ndcId = id; parts.removeFirst() }
        }
        guard let kind = parts.first else { return nil }
        let object = parts.count > 1 ? parts[1] : nil
        switch kind {
        case "user-profile": guard let object else { return nil }; self = .user(uid: object, ndcId: ndcId)
        case "blog", "announcement": guard let object else { return nil }; self = .post(postId: object, ndcId: ndcId)
        case "item": guard let object else { return nil }; self = .wiki(itemId: object, ndcId: ndcId)
        case "chat-thread": guard let object else { return nil }; self = .chat(threadId: object, ndcId: ndcId)
        case "community", "home": self = .community(ndcId: Int(object ?? "") ?? ndcId)
        default: return nil
        }
    }
}

extension AminoClient {
    /// Turns a share link into where it leads, using the server's link-resolution.
    public func resolveLink(_ url: URL) async throws -> AppLink? {
        try await perform(Endpoint<AppLink?>(.get, "/g/s/link-resolution", query: [("q", url.absoluteString)]) { data in
            let info = try ResponseReader.decode(data).object("linkInfoV2")
            if let full = info?.object("extensions")?.object("linkInfo")?.string("fullPath"),
               let link = URL(string: full).flatMap(AppLink.init) {
                return link
            }
            return info?.string("path").flatMap { AppLink(path: $0) }
        })
    }

    /// A short share link for a user (objectType 0), post (1), chat (12) or community (15).
    public func shareLink(objectId: String, objectType: Int, ndcId: Int) async throws -> URL? {
        try await perform(Endpoint<URL?>(.post, APIPath.scope(ndcId) + "/link-resolution",
                                         body: ["objectId": .string(objectId), "objectType": .int(objectType), "targetCode": 1]) { data in
            try ResponseReader.decode(data).object("linkInfoV2")?.object("extensions")?.object("linkInfo")?.url("shareURLShortCode")
        })
    }

    // MARK: Safety

    /// Everyone the user has blocked.
    public func blockedUids() async throws -> [String] {
        try await perform(Endpoint<[String]>(.get, "/g/s/block/full-list", query: [("start", "0"), ("size", "2000")]) { data in
            try ResponseReader.decode(data).value("blockedUidList", [String].self) ?? []
        })
    }

    public func block(_ uid: String) async throws {
        try await perform(.action(.post, "/g/s/block/\(uid)"))
    }

    public func unblock(_ uid: String) async throws {
        try await perform(.action(.delete, "/g/s/block/\(uid)"))
    }

    /// Reports something to the community's moderators. objectType 0 is a user.
    public func report(objectId: String, objectType: Int, reason: ReportReason, message: String, ndcId: Int) async throws {
        try await perform(.action(.post, APIPath.scope(ndcId) + "/flag",
                                  body: ["objectId": .string(objectId), "objectType": .int(objectType),
                                         "flagType": .int(reason.rawValue), "message": .string(message)]))
    }
}

/// Report reasons, as the server's flag center groups them.
public enum ReportReason: Int, Sendable, CaseIterable, Identifiable {
    case bullying = 0, inappropriate = 1, spam = 2, artTheft = 3, offTopic = 4, trolling = 5, other = 200

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .bullying: "Bullying"
        case .inappropriate: "Inappropriate content"
        case .spam: "Spam"
        case .artTheft: "Art theft"
        case .offTopic: "Off-topic"
        case .trolling: "Trolling"
        case .other: "Something else"
        }
    }
}
