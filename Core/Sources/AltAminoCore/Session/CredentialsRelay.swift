import AminoKit
import Foundation

/// Saves session changes as they happen and tells the session about them.
final class CredentialsRelay: Sendable {
    private let store: SessionStore
    private let handler = LockedValue<(@Sendable (Credentials?) -> Void)?>(nil)

    init(store: SessionStore) {
        self.store = store
    }

    func onChange(_ handler: @escaping @Sendable (Credentials?) -> Void) {
        self.handler.set(handler)
    }

    func changed(_ credentials: Credentials?) {
        store.saveCredentials(credentials)
        handler.get()?(credentials)
    }
}

/// A value behind a lock.
final class LockedValue<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) { self.value = value }

    func get() -> Value { lock.withLock { value } }
    func set(_ new: Value) { lock.withLock { value = new } }
}
