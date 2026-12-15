import Foundation

/// Tells the connection when a socket's handshake finished or failed. URLSession only reports this
/// through its delegate.
final class SocketDelegate: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var waiters: [Int: ResumeOnce<Bool>] = [:]
    private var outcomes: [Int: Bool] = [:]

    /// Waits until the handshake succeeds (true) or fails or times out (false).
    func waitForOpen(_ task: URLSessionWebSocketTask, timeout: Duration) async -> Bool {
        let id = task.taskIdentifier
        return await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            let once = ResumeOnce(done)
            let early: Bool? = lock.withLock {
                if let outcome = outcomes.removeValue(forKey: id) { return outcome }
                waiters[id] = once
                return nil
            }
            if let early {
                once.resume(early)
                return
            }
            Task {
                try? await Task.sleep(for: timeout)
                self.finish(id, false)
            }
        }
    }

    private func finish(_ id: Int, _ opened: Bool) {
        let waiter: ResumeOnce<Bool>? = lock.withLock {
            if let waiter = waiters.removeValue(forKey: id) { return waiter }
            outcomes[id] = opened
            return nil
        }
        waiter?.resume(opened)
    }

    func forget(_ task: URLSessionTask) {
        lock.withLock {
            outcomes[task.taskIdentifier] = nil
            waiters[task.taskIdentifier] = nil
        }
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        finish(webSocketTask.taskIdentifier, true)
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        finish(webSocketTask.taskIdentifier, false)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        finish(task.taskIdentifier, false)
    }
}
