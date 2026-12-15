import CryptoKit
import Foundation

/// Device IDs and request signatures the AltAmino server checks.
public enum Signing {
    /// A new device ID: hex(prefix + 20 random bytes) + hex(HMAC-SHA1 of those bytes), uppercased.
    /// Generate one per install and keep it; the server ties sessions and push devices to it.
    public static func makeDeviceID() -> String {
        var generator = SystemRandomNumberGenerator()
        let random = (0..<20).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        let body = Data([ClientKeys.devicePrefix] + random)
        let mac = HMAC<Insecure.SHA1>.authenticationCode(for: body, using: SymmetricKey(data: ClientKeys.device))
        return (body.hexString + Data(mac).hexString).uppercased()
    }

    /// Whether a device ID has the right shape and a valid HMAC.
    public static func isValidDeviceID(_ id: String) -> Bool {
        guard let bytes = Data(hexString: id), bytes.count == 41, bytes.first == ClientKeys.devicePrefix else { return false }
        let mac = HMAC<Insecure.SHA1>.authenticationCode(for: bytes.prefix(21), using: SymmetricKey(data: ClientKeys.device))
        return Data(mac) == bytes.suffix(20)
    }

    /// NDC-MSG-SIG: base64(prefix + HMAC-SHA1(body)).
    public static func signature(for body: Data) -> String {
        let mac = HMAC<Insecure.SHA1>.authenticationCode(for: body, using: SymmetricKey(data: ClientKeys.signature))
        return (Data([ClientKeys.signaturePrefix]) + Data(mac)).base64EncodedString()
    }
}

extension Data {
    var hexString: String { map { String(format: "%02x", $0) }.joined() }

    init?(hexString: String) {
        guard hexString.count.isMultiple(of: 2) else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(hexString.count / 2)
        var index = hexString.startIndex
        while index < hexString.endIndex {
            let next = hexString.index(index, offsetBy: 2)
            guard let byte = UInt8(hexString[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        self.init(bytes)
    }
}
