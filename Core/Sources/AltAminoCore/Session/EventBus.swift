import AminoKit
import Foundation

/// Things the shared state reacts to: pushes from the server and changes made in this app.
public enum CoreEvent: Sendable {
    case realtime(RealtimeEvent)
    /// The websocket came back after being down; anything on screen may have missed messages.
    case reconnected
    /// This app sent a message.
    case sent(ChatMessage)
    /// This app marked a chat read.
    case read(ndcId: Int, threadId: String, at: Date)
    /// This app changed a chat's settings.
    case threadChanged(ChatThread)
    /// This app left a chat.
    case left(ndcId: Int, threadId: String)
}

/// Fans events out to every open chat list and chat room on the main actor.
@MainActor
final class EventBus {
    private var handlers: [UUID: @MainActor (CoreEvent) -> Void] = [:]

    func subscribe(_ handler: @escaping @MainActor (CoreEvent) -> Void) -> EventSubscription {
        let id = UUID()
        handlers[id] = handler
        return EventSubscription { [weak self] in
            Task { @MainActor in self?.handlers[id] = nil }
        }
    }

    func publish(_ event: CoreEvent) {
        for handler in handlers.values { handler(event) }
    }
}

/// Keep it to keep receiving events; release it (or call `cancel`) to stop.
public final class EventSubscription: Sendable {
    private let onCancel: @Sendable () -> Void

    init(onCancel: @escaping @Sendable () -> Void) {
        self.onCancel = onCancel
    }

    deinit { onCancel() }

    public func cancel() { onCancel() }
}

/// Where a list or screen is in loading its content.
public enum LoadState: Equatable, Sendable {
    case idle
    case loading
    case loaded
    case failed(AminoError)

    public var isLoading: Bool { self == .loading }

    public var error: AminoError? {
        if case .failed(let error) = self { return error }
        return nil
    }
}

extension AminoError {
    /// Wraps whatever was thrown so the UI always gets a message to show.
    public static func wrap(_ error: Error) -> AminoError {
        if let error = error as? AminoError { return error }
        return AminoError(.decoding, message: error.localizedDescription)
    }
}
