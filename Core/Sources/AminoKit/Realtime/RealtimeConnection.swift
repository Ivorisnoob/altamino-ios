import Foundation
import os

/// The realtime websocket. Keeps one connection open while started: reconnects with backoff,
/// renews the session when the server closes the socket because it expired, and pings to notice
/// dead connections quickly.
///
/// `events` has a single consumer; fan it out yourself if several parts of the app need it.
public actor RealtimeConnection {
    public nonisolated let events: AsyncStream<RealtimeEvent>
    private let continuation: AsyncStream<RealtimeEvent>.Continuation

    private let client: AminoClient
    private let urlSession: URLSession
    private let delegate = SocketDelegate()
    private let log = Logger(subsystem: "top.altamino.core", category: "realtime")

    public private(set) var state: RealtimeState = .offline
    private var loop: Task<Void, Never>?
    private var backoffSleep: Task<Void, Never>?
    private var socket: URLSessionWebSocketTask?
    private var requestCounter = 0
    /// Bumped by start/stop, so a loop that was stopped can't touch state after a new one began.
    private var generation = 0
    /// Requests waiting for the server's answer, by request id.
    private var waiting: [String: CheckedContinuation<JSONValue, Error>] = [:]

    public init(client: AminoClient) {
        self.client = client
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        urlSession = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        (events, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(500))
    }

    deinit {
        loop?.cancel()
        continuation.finish()
    }

    /// Starts connecting (no-op if already started).
    public func start() {
        guard loop == nil else { return }
        generation += 1
        let current = generation
        loop = Task { await self.run(current) }
    }

    /// Closes the connection and stops reconnecting.
    public func stop() {
        generation += 1
        loop?.cancel()
        loop = nil
        backoffSleep?.cancel()
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        failWaiting()
        setState(.offline)
    }

    /// Skips the remaining backoff, e.g. when the app comes to the foreground or the network returns.
    public func reconnectNow() {
        if loop == nil { start() } else { backoffSleep?.cancel() }
    }

    // MARK: - Sending

    /// Sends a raw frame {"t": type, "o": payload}. Returns false when offline.
    @discardableResult
    public func send(type: Int, payload: [String: JSONValue]) async -> Bool {
        guard state == .online, let socket else { return false }
        var payload = payload
        if payload["id"] == nil { payload["id"] = .string(nextRequestId()) }
        let frame: JSONValue = ["t": .int(type), "o": .object(payload)]
        guard let data = try? JSONEncoder().encode(frame), let text = String(data: data, encoding: .utf8) else { return false }
        do {
            try await socket.send(.string(text))
            return true
        } catch {
            return false
        }
    }

    /// Tells the chat this user is typing (or stopped).
    @discardableResult
    public func setTyping(_ typing: Bool, ndcId: Int, threadId: String) async -> Bool {
        let scope = ndcId == 0 ? "g" : "x\(ndcId)"
        return await send(type: typing ? 304 : 306, payload: [
            "ndcId": .int(ndcId),
            "actions": ["Typing"],
            "target": .string("ndc://\(scope)/chat-thread/\(threadId)"),
            "params": ["threadType": 2],
        ])
    }

    /// Subscribes to (or leaves) a chat's typing topic, so `.typing` events arrive for it.
    @discardableResult
    public func watchTyping(_ watch: Bool, ndcId: Int, threadId: String) async -> Bool {
        await send(type: watch ? 300 : 302, payload: [
            "ndcId": .int(ndcId),
            "topic": .string(TypingTopic.name(ndcId: ndcId, threadId: threadId, started: true)),
        ])
    }

    /// Sends a frame and waits for the server's answer to it, matched by request id. Returns the
    /// answer's "o". Throws the server's error, or a network error when offline or when no answer
    /// comes in time.
    public func request(type: Int, payload: [String: JSONValue], timeout: Duration = .seconds(10)) async throws -> JSONValue {
        let id = nextRequestId()
        var payload = payload
        payload["id"] = .string(id)
        return try await withCheckedThrowingContinuation { continuation in
            waiting[id] = continuation
            Task {
                guard await send(type: type, payload: payload) else {
                    answer(id, with: .failure(AminoError(.network(.notConnectedToInternet), message: "Not connected. Try again in a moment.")))
                    return
                }
                try? await Task.sleep(for: timeout)
                answer(id, with: .failure(AminoError(.network(.timedOut), message: "The server didn't answer. Try again.")))
            }
        }
    }

    private func answer(_ id: String, with result: Result<JSONValue, Error>) {
        waiting.removeValue(forKey: id)?.resume(with: result)
    }

    /// The socket closed: nothing waiting will get an answer on it.
    private func failWaiting() {
        let all = waiting
        waiting.removeAll()
        for continuation in all.values {
            continuation.resume(throwing: AminoError(.network(.networkConnectionLost), message: "The connection dropped. Try again."))
        }
    }

    private func nextRequestId() -> String {
        requestCounter += 1
        return "\(Int(Date().timeIntervalSince1970 * 1000) % 1_000_000_000)\(requestCounter % 100)"
    }

    // MARK: - Connection loop

    private func run(_ myGeneration: Int) async {
        var failures = 0
        reconnecting: while !Task.isCancelled && generation == myGeneration {
            guard let request = await client.socketRequest() else {
                log.info("no session; realtime stays offline")
                break
            }
            setState(.connecting)
            let outcome = await connectAndReceive(request)
            if Task.isCancelled || generation != myGeneration { return }
            socket = nil
            setState(.offline)

            switch outcome {
            case .wasOnline:
                failures = 0
            case .failed:
                failures += 1
            case .sessionRejected:
                failures += 1
                do {
                    try await client.renewSession()
                } catch {
                    if await client.credentials == nil { break reconnecting } // signed out for good
                }
            }
            // 0.5, 1, 2, 4 ... up to 30 s, with jitter so many clients don't reconnect in step.
            let base = failures == 0 ? 0.5 : min(30, 0.5 * pow(2, Double(failures)))
            let delay = base * Double.random(in: 0.8...1.2)
            let sleeper = Task { _ = try? await Task.sleep(for: .seconds(delay)) }
            backoffSleep = sleeper
            await sleeper.value
            backoffSleep = nil
        }
        guard generation == myGeneration else { return }
        loop = nil
        setState(.offline)
    }

    private enum Outcome { case wasOnline, failed, sessionRejected }

    private func connectAndReceive(_ request: URLRequest) async -> Outcome {
        let task = urlSession.webSocketTask(with: request)
        task.maximumMessageSize = 4 << 20
        socket = task
        task.resume()

        defer { delegate.forget(task) }
        guard await delegate.waitForOpen(task, timeout: .seconds(15)) else {
            let status = (task.response as? HTTPURLResponse)?.statusCode ?? 0
            log.error("realtime handshake failed (HTTP \(status), close \(task.closeCode.rawValue))")
            task.cancel(with: .goingAway, reason: nil)
            return Self.sessionWasRejected(task) ? .sessionRejected : .failed
        }
        setState(.online)
        log.info("realtime online")

        // Pongs only get through while a receive is pending, so a slow one isn't proof of a dead
        // connection; give up after two missed in a row.
        let keepAlive = Task { [weak self] in
            var missed = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(25))
                if Task.isCancelled { return }
                guard let self else { return }
                missed = await self.ping(task, timeout: .seconds(15)) ? 0 : missed + 1
                if missed >= 2 {
                    task.cancel(with: .goingAway, reason: nil)
                    return
                }
            }
        }
        defer { keepAlive.cancel() }

        while !Task.isCancelled {
            do {
                let message = try await task.receive()
                let data: Data
                switch message {
                case .string(let text): data = Data(text.utf8)
                case .data(let bytes): data = bytes
                @unknown default: continue
                }
                if !waiting.isEmpty, let reply = FrameParser.reply(data), waiting[reply.id] != nil {
                    answer(reply.id, with: reply.result)
                }
                if let event = FrameParser.parse(data) { continuation.yield(event) }
            } catch {
                break
            }
        }
        task.cancel(with: .goingAway, reason: nil)
        failWaiting()
        log.info("realtime closed (code \(task.closeCode.rawValue))")
        return Self.sessionWasRejected(task) ? .sessionRejected : .wasOnline
    }

    /// Sends a ping and waits for the pong, up to `timeout`.
    private func ping(_ task: URLSessionWebSocketTask, timeout: Duration) async -> Bool {
        await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            // URLSession can call the handler more than once, or never; the first answer wins.
            let once = ResumeOnce(done)
            task.sendPing { error in once.resume(error == nil) }
            Task {
                try? await Task.sleep(for: timeout)
                once.resume(false)
            }
        }
    }

    /// The server closes with 1008 when the sid is expired or revoked.
    private static func sessionWasRejected(_ task: URLSessionWebSocketTask) -> Bool {
        if let http = task.response as? HTTPURLResponse, http.statusCode == 401 || http.statusCode == 403 { return true }
        guard task.closeCode == .policyViolation else { return false }
        let reason = task.closeReason.flatMap { String(data: $0, encoding: .utf8) }?.lowercased() ?? ""
        return reason.contains("session") || reason.contains("unauthori")
    }

    private func setState(_ new: RealtimeState) {
        guard state != new else { return }
        state = new
        continuation.yield(.state(new))
    }
}
