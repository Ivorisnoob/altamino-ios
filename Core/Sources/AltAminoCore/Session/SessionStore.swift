import AminoKit
import Foundation
import Security

/// Where the session and device ID are kept between launches.
public protocol SessionStore: Sendable {
    func loadCredentials() -> Credentials?
    func saveCredentials(_ credentials: Credentials?)
    func loadDeviceID() -> String?
    func saveDeviceID(_ deviceID: String)
}

/// The keychain. Survives reinstalls on iOS, so the device ID stays stable too.
public struct KeychainSessionStore: SessionStore {
    public let service: String

    public init(service: String = "top.altamino.session") {
        self.service = service
    }

    public func loadCredentials() -> Credentials? {
        read("credentials").flatMap { try? JSONDecoder().decode(Credentials.self, from: $0) }
    }

    public func saveCredentials(_ credentials: Credentials?) {
        if let credentials, let data = try? JSONEncoder().encode(credentials) {
            write(data, account: "credentials")
        } else {
            delete("credentials")
        }
    }

    public func loadDeviceID() -> String? {
        read("deviceID").flatMap { String(data: $0, encoding: .utf8) }
    }

    public func saveDeviceID(_ deviceID: String) {
        write(Data(deviceID.utf8), account: "deviceID")
    }

    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    private func read(_ account: String) -> Data? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    private func write(_ data: Data, account: String) {
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(query(account) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            SecItemAdd(query(account).merging(attributes) { $1 } as CFDictionary, nil)
        }
    }

    private func delete(_ account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}

/// A JSON file readable only by the current user. For the command line tool, where the keychain
/// would ask for permission after every rebuild.
public struct FileSessionStore: SessionStore {
    public let url: URL

    private struct Contents: Codable {
        var deviceID: String?
        var credentials: Credentials?
    }

    public init(url: URL) {
        self.url = url
    }

    public func loadCredentials() -> Credentials? { read().credentials }
    public func loadDeviceID() -> String? { read().deviceID }

    public func saveCredentials(_ credentials: Credentials?) {
        var contents = read()
        contents.credentials = credentials
        write(contents)
    }

    public func saveDeviceID(_ deviceID: String) {
        var contents = read()
        contents.deviceID = deviceID
        write(contents)
    }

    private func read() -> Contents {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Contents.self, from: $0) } ?? Contents()
    }

    private func write(_ contents: Contents) {
        guard let data = try? JSONEncoder().encode(contents) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

/// Keeps nothing. For previews.
public final class MemorySessionStore: SessionStore, @unchecked Sendable {
    private let lock = NSLock()
    private var credentials: Credentials?
    private var deviceID: String?

    public init(credentials: Credentials? = nil) {
        self.credentials = credentials
    }

    public func loadCredentials() -> Credentials? { lock.withLock { credentials } }
    public func saveCredentials(_ credentials: Credentials?) { lock.withLock { self.credentials = credentials } }
    public func loadDeviceID() -> String? { lock.withLock { deviceID } }
    public func saveDeviceID(_ deviceID: String) { lock.withLock { self.deviceID = deviceID } }
}
