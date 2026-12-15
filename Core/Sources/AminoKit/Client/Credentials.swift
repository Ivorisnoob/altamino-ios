import Foundation

/// A signed-in session.
public struct Credentials: Codable, Sendable, Hashable {
    /// The account's user id (the server's auid).
    public var uid: String
    /// The session token. Expires after a day; the client renews it with `secret`.
    public var sid: String
    /// A long-lived login token (90 days, renewed with every sid) so the password never has to be stored.
    public var secret: String?
    /// The account email; the server wants it next to `secret` when renewing.
    public var email: String

    public init(uid: String, sid: String, secret: String?, email: String) {
        self.uid = uid
        self.sid = sid
        self.secret = secret
        self.email = email
    }
}

/// Which servers to talk to and how to introduce ourselves.
public struct ServerConfiguration: Sendable, Hashable {
    public var apiBase: URL
    public var socketURL: URL
    /// The server only accepts known client User-Agents (helpers/processors/useragent.py).
    public var userAgent: String
    public var language: String

    public init(apiBase: URL, socketURL: URL, userAgent: String, language: String = "en") {
        self.apiBase = apiBase
        self.socketURL = socketURL
        self.userAgent = userAgent
        self.language = language
    }

    public static let altamino = ServerConfiguration(
        apiBase: URL(string: "https://service.altamino.top/api/v1")!,
        socketURL: URL(string: "wss://ws2.altamino.top/")!,
        userAgent: "Apple iPhone14,5 iOS v18.0 Main/3.24.0"
    )
}
