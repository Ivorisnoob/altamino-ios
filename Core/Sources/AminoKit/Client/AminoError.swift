import Foundation

/// Everything that can go wrong talking to the server.
public struct AminoError: Error, Sendable, Equatable, LocalizedError {
    public enum Kind: Sendable, Equatable {
        /// The server answered with a non-zero api:statuscode.
        case api(code: Int)
        /// An HTTP error without an api:statuscode body.
        case http(status: Int)
        /// No connection, timeout, DNS failure and so on.
        case network(URLError.Code)
        /// The response wasn't the JSON we expected.
        case decoding
        /// The call needs a signed-in session and there isn't one.
        case notSignedIn
    }

    public let kind: Kind
    public let message: String

    public init(_ kind: Kind, message: String) {
        self.kind = kind
        self.message = message
    }

    public var errorDescription: String? { message }

    /// The api:statuscode, when the server sent one.
    public var code: Int? {
        if case .api(let code) = kind { return code }
        return nil
    }

    public var isNetwork: Bool {
        if case .network = kind { return true }
        return false
    }
}

/// api:statuscode values the client reacts to. Taken from the server's objects/errors.py.
public enum APICode {
    public static let unsupportedClient = 100
    public static let invalidRequest = 103
    public static let sessionExpired = 105
    public static let dataNotExist = 107
    public static let notEnoughRights = 110
    public static let invalidLogin = 200
    public static let accountDisabled = 201
    public static let tooManyRequests = 219
    public static let userBanned = 229
    public static let userStruck = 230
    public static let accountDeleted = 246
    /// "Sesame is bugging": also what exist-single answers when there is no such chat.
    public static let noSuchChat = 1600
    public static let userNotJoined = 1612
    public static let viewModeEnabled = 1663
    public static let messageTooLong = 1664
    public static let requestExpired = 10501
    /// Store purchases.
    public static let notEnoughCoins = 4300
    public static let membershipRequired = 4101
}
