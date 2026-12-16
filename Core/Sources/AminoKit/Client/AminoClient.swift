import Foundation
import os

/// Talks to the AltAmino API. Signs every request, keeps the session alive by renewing it with the
/// login secret when it expires, follows the server's clock so signed bodies are never "expired",
/// and retries reads that fail because the connection dropped.
///
/// One instance per signed-in account. All of its methods are safe to call from any task.
public actor AminoClient {
    public nonisolated let deviceID: String
    public nonisolated let server: ServerConfiguration

    public private(set) var credentials: Credentials?
    private var credentialsObserver: (@Sendable (Credentials?) -> Void)?
    private var renewal: Task<Credentials, Error>?
    /// Server time minus local time, when the phone's clock is noticeably off.
    private var clockOffset: TimeInterval = 0
    private let urlSession: URLSession
    private let log = Logger(subsystem: "top.altamino.core", category: "api")

    /// `onCredentialsChange` is called whenever the session changes (signed in, renewed, signed out or
    /// revoked by the server). Persist the value there.
    /// Where cached answers go (a folder per account is made inside). Nil turns caching off.
    private let cacheRoot: URL?

    public init(
        deviceID: String, server: ServerConfiguration = .altamino, credentials: Credentials? = nil,
        cacheRoot: URL? = nil,
        onCredentialsChange: (@Sendable (Credentials?) -> Void)? = nil
    ) {
        self.cacheRoot = cacheRoot
        self.deviceID = deviceID
        self.server = server
        self.credentials = credentials
        credentialsObserver = onCredentialsChange
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpMaximumConnectionsPerHost = 6
        urlSession = URLSession(configuration: config)
    }

    /// Replaces the session-change callback given at init.
    public func observeCredentials(_ observer: @escaping @Sendable (Credentials?) -> Void) {
        credentialsObserver = observer
    }

    /// The time on the server's clock.
    public var serverDate: Date { Date().addingTimeInterval(clockOffset) }

    public var isSignedIn: Bool { credentials != nil }

    // MARK: - Cache

    private func cacheFile(_ key: String?) -> URL? {
        guard let key, let cacheRoot, let uid = credentials?.uid else { return nil }
        let safe = key.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" }
        return cacheRoot.appendingPathComponent(uid, isDirectory: true).appendingPathComponent(String(safe) + ".json")
    }

    /// The last answer kept for this call, if any (see `Endpoint.cached(as:)`).
    public func cachedValue<Response>(_ endpoint: Endpoint<Response>) -> Response? {
        guard let file = cacheFile(endpoint.cacheKey), let data = try? Data(contentsOf: file) else { return nil }
        return try? endpoint.decode(data)
    }

    /// Forgets everything cached for the signed-in account.
    public func clearCache() {
        guard let cacheRoot, let uid = credentials?.uid else { return }
        try? FileManager.default.removeItem(at: cacheRoot.appendingPathComponent(uid, isDirectory: true))
    }

    // MARK: - Calling the API

    public func perform<Response>(_ endpoint: Endpoint<Response>) async throws -> Response {
        let data = try await send(endpoint, mayRenew: true, mayResync: true)
        do {
            let value = try endpoint.decode(data)
            if let file = cacheFile(endpoint.cacheKey) {
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
            return value
        } catch let error as AminoError {
            throw error
        } catch {
            log.error("decode failed for \(endpoint.path, privacy: .public): \(String(describing: error), privacy: .public)")
            throw AminoError(.decoding, message: "The server sent something this app couldn't read.")
        }
    }

    private func send<Response>(_ endpoint: Endpoint<Response>, mayRenew: Bool, mayResync: Bool) async throws -> Data {
        var attempt = 0
        while true {
            let usedSid = credentials?.sid
            if endpoint.requiresSession && usedSid == nil {
                throw AminoError(.notSignedIn, message: "You're signed out.")
            }
            let request = try makeRequest(endpoint)
            let started = Date()

            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await urlSession.data(for: request)
            } catch let error as URLError {
                if error.code == .cancelled { throw CancellationError() }
                if endpoint.isIdempotent, attempt < 2, Self.isTransient(error.code) {
                    attempt += 1
                    try await Task.sleep(for: .milliseconds(400 * attempt * attempt))
                    continue
                }
                throw AminoError(.network(error.code), message: Self.describe(error))
            }

            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let envelope = try? JSONDecoder().decode(Envelope.self, from: data)
            if let serverTime = envelope?.timestamp.flatMap(AminoDate.parse) {
                syncClock(serverTime: serverTime, sentAt: started)
            }
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            log.debug("\(endpoint.method.rawValue, privacy: .public) \(endpoint.path, privacy: .public) → \(status) code \(envelope?.code ?? -1) in \(ms) ms")

            if let code = envelope?.code, code != 0 {
                if code == APICode.sessionExpired, mayRenew, endpoint.requiresSession, credentials?.secret != nil {
                    _ = try await renewSession(replacing: usedSid)
                    return try await send(endpoint, mayRenew: false, mayResync: mayResync)
                }
                if code == APICode.requestExpired, mayResync, endpoint.method == .post {
                    // The clock was just re-synced from this answer; sign again with the right time.
                    return try await send(endpoint, mayRenew: mayRenew, mayResync: false)
                }
                throw AminoError(.api(code: code), message: envelope?.message ?? "The server said no (\(code)).")
            }
            if status >= 400 {
                if endpoint.isIdempotent, attempt < 2, [502, 503, 504].contains(status) {
                    attempt += 1
                    try await Task.sleep(for: .milliseconds(400 * attempt * attempt))
                    continue
                }
                throw AminoError(.http(status: status), message: "The server had a problem (HTTP \(status)).")
            }
            return data
        }
    }

    private func makeRequest<Response>(_ endpoint: Endpoint<Response>) throws -> URLRequest {
        var string = server.apiBase.absoluteString + endpoint.path
        if !endpoint.query.isEmpty {
            string += "?" + endpoint.query.map { "\(Self.escape($0.0))=\(Self.escape($0.1))" }.joined(separator: "&")
        }
        guard let url = URL(string: string) else {
            throw AminoError(.http(status: 0), message: "Bad request path \(endpoint.path)")
        }
        var request = URLRequest(url: url)
        request.httpMethod = endpoint.method.rawValue
        applyHeaders(to: &request)
        if let upload = endpoint.upload {
            request.httpBody = upload.data
            request.setValue(upload.contentType, forHTTPHeaderField: "Content-Type")
            request.setValue(Signing.signature(for: upload.data), forHTTPHeaderField: "NDC-MSG-SIG")
        } else if var body = endpoint.body {
            body["timestamp"] = .int(Int(serverDate.timeIntervalSince1970 * 1000))
            let data = try JSONEncoder().encode(body)
            request.httpBody = data
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.setValue(Signing.signature(for: data), forHTTPHeaderField: "NDC-MSG-SIG")
        }
        return request
    }

    private func applyHeaders(to request: inout URLRequest) {
        request.setValue(server.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(deviceID, forHTTPHeaderField: "NDCDEVICEID")
        request.setValue(server.language, forHTTPHeaderField: "NDCLANG")
        request.setValue(server.language, forHTTPHeaderField: "Accept-Language")
        if let credentials {
            request.setValue("sid=\(credentials.sid)", forHTTPHeaderField: "NDCAUTH")
            request.setValue(credentials.uid, forHTTPHeaderField: "AUID")
        }
    }

    private func syncClock(serverTime: Date, sentAt: Date) {
        // The server's timestamp has one-second precision; only follow it when the phone is clearly off.
        let offset = serverTime.timeIntervalSince(sentAt)
        clockOffset = abs(offset) > 10 ? offset : 0
    }

    // MARK: - Session

    /// Signs in with email and password. The password is used once and never kept.
    public func signIn(email: String, password: String) async throws -> SignInResult {
        try await signIn(email: email, secret: "0 \(password)")
    }

    /// Ends the session on the server (best effort) and forgets it here.
    public func signOut() async {
        clearCache()
        if credentials != nil {
            _ = try? await send(Endpoint<Void>.action(.post, "/g/s/auth/logout"), mayRenew: false, mayResync: true)
        }
        setCredentials(nil)
    }

    /// Replaces the session, e.g. with one restored from the keychain at launch.
    public func restore(_ credentials: Credentials?) {
        self.credentials = credentials
    }

    /// Gets a fresh sid with the login secret. Concurrent callers share one renewal.
    /// Signs out if the server rejects the secret (password changed, account banned).
    @discardableResult
    public func renewSession() async throws -> Credentials {
        try await renewSession(replacing: credentials?.sid)
    }

    private func renewSession(replacing staleSid: String?) async throws -> Credentials {
        if let current = credentials, current.sid != staleSid { return current } // someone else already renewed
        if let renewal { return try await renewal.value }
        guard let current = credentials, let secret = current.secret else {
            throw AminoError(.api(code: APICode.sessionExpired), message: "Your session expired. Sign in again.")
        }
        let task = Task { () throws -> Credentials in
            do {
                return try await self.signIn(email: current.email, secret: secret).credentials
            } catch let error as AminoError where Self.endsSession(error) {
                self.setCredentials(nil)
                throw error
            }
        }
        renewal = task
        defer { renewal = nil }
        log.info("renewing session")
        return try await task.value
    }

    private func signIn(email: String, secret: String) async throws -> SignInResult {
        let body: [String: JSONValue] = [
            "email": .string(email),
            "secret": .string(secret),
            "clientType": 100,
            "deviceID": .string(deviceID),
            "action": "normal",
            "v": 2,
        ]
        let endpoint = Endpoint<SignInResult>(.post, "/g/s/auth/login", body: body, requiresSession: false) { data in
            let c = try ResponseReader.decode(data)
            guard let sid = c.nonEmptyString("sid"), let uid = c.nonEmptyString("auid") else {
                throw AminoError(.decoding, message: "Sign-in answer had no session.")
            }
            let newSecret = c.nonEmptyString("secret")
            return SignInResult(
                credentials: Credentials(uid: uid, sid: sid, secret: newSecret, email: email),
                profile: c.value("userProfile", UserProfile.self)
            )
        }
        let data = try await send(endpoint, mayRenew: false, mayResync: true)
        var result = try endpoint.decode(data)
        // Renewing with a token always mints a new one; keep the old one if it ever doesn't.
        if result.credentials.secret == nil, !secret.hasPrefix("0 ") { result.credentials.secret = secret }
        setCredentials(result.credentials)
        return result
    }

    private func setCredentials(_ new: Credentials?) {
        guard credentials != new else { return }
        credentials = new
        credentialsObserver?(new)
    }

    private static func endsSession(_ error: AminoError) -> Bool {
        guard let code = error.code else { return false }
        return [APICode.invalidLogin, APICode.accountDisabled, APICode.userBanned, APICode.accountDeleted].contains(code)
    }

    // MARK: - Websocket handshake

    /// A signed request for the realtime socket: signbody "deviceID|timestamp", signed like a POST body.
    public func socketRequest() -> URLRequest? {
        guard let credentials else { return nil }
        let signbody = "\(deviceID)|\(Int(serverDate.timeIntervalSince1970 * 1000))"
        guard let url = URL(string: server.socketURL.absoluteString + "?signbody=" + Self.escape(signbody)) else { return nil }
        var request = URLRequest(url: url)
        request.setValue(server.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(deviceID, forHTTPHeaderField: "NDCDEVICEID")
        request.setValue("sid=\(credentials.sid)", forHTTPHeaderField: "NDCAUTH")
        request.setValue(credentials.uid, forHTTPHeaderField: "AUID")
        request.setValue(Signing.signature(for: Data(signbody.utf8)), forHTTPHeaderField: "NDC-MSG-SIG")
        // Ask for LiveKit media credentials (t 201) instead of Agora ones, like the Android client.
        request.setValue("livekit/1", forHTTPHeaderField: "X-Kioraa-RTC")
        return request
    }

    // MARK: - Helpers

    static func escape(_ s: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+|?#/:")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    private static func isTransient(_ code: URLError.Code) -> Bool {
        [.timedOut, .networkConnectionLost, .cannotConnectToHost, .dnsLookupFailed, .cannotFindHost, .secureConnectionFailed]
            .contains(code)
    }

    private static func describe(_ error: URLError) -> String {
        switch error.code {
        case .notConnectedToInternet, .dataNotAllowed: return "You're offline."
        case .timedOut: return "The server took too long to answer."
        default: return "Couldn't reach the server."
        }
    }
}

public struct SignInResult: Sendable {
    public var credentials: Credentials
    public var profile: UserProfile?
}

/// The status fields every answer carries.
private struct Envelope: Decodable {
    let code: Int?
    let message: String?
    let timestamp: String?

    enum CodingKeys: String, CodingKey {
        case code = "api:statuscode"
        case message = "api:message"
        case timestamp = "api:timestamp"
    }
}
