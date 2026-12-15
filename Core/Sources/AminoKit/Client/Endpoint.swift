import Foundation

/// One API call: where it goes, what it sends and how to read the answer.
public struct Endpoint<Response: Sendable>: Sendable {
    public enum Method: String, Sendable {
        case get = "GET", post = "POST", delete = "DELETE"
    }

    public var method: Method
    /// Path under the API base, without a query: "/x123/s/chat/thread".
    public var path: String
    public var query: [(String, String)]
    /// The JSON body of a POST. The client adds the timestamp and signs it.
    public var body: [String: JSONValue]?
    public var requiresSession: Bool
    let decode: @Sendable (Data) throws -> Response

    public init(
        _ method: Method, _ path: String, query: [(String, String)] = [], body: [String: JSONValue]? = nil,
        requiresSession: Bool = true, decode: @escaping @Sendable (Data) throws -> Response
    ) {
        self.method = method
        self.path = path
        self.query = query
        self.body = body
        self.requiresSession = requiresSession
        self.decode = decode
    }

    /// Safe to repeat after a dropped connection.
    var isIdempotent: Bool { method == .get }
}

extension Endpoint where Response: Decodable {
    /// Reads one top-level field of the answer, e.g. "thread".
    public static func field(
        _ path: String, method: Method = .get, query: [(String, String)] = [], body: [String: JSONValue]? = nil,
        requiresSession: Bool = true, key: String
    ) -> Endpoint {
        Endpoint(method, path, query: query, body: body, requiresSession: requiresSession) { data in
            guard let value = try ResponseReader.decode(data).value(key, Response.self) else {
                throw AminoError(.decoding, message: "The server's answer had no \(key).")
            }
            return value
        }
    }

    /// Decodes the whole answer.
    public static func whole(
        _ path: String, method: Method = .get, query: [(String, String)] = [], body: [String: JSONValue]? = nil,
        requiresSession: Bool = true
    ) -> Endpoint {
        Endpoint(method, path, query: query, body: body, requiresSession: requiresSession) { data in
            try JSONDecoder().decode(Response.self, from: data)
        }
    }
}

extension Endpoint {
    /// Reads a list field, skipping entries that don't decode.
    public static func list<Item: Decodable & Sendable>(
        _ path: String, method: Method = .get, query: [(String, String)] = [], body: [String: JSONValue]? = nil,
        requiresSession: Bool = true, key: String
    ) -> Endpoint where Response == [Item] {
        Endpoint(method, path, query: query, body: method == .post ? (body ?? [:]) : body, requiresSession: requiresSession) { data in
            try ResponseReader.decode(data).list(key, of: Item.self)
        }
    }
}

extension Endpoint where Response == Void {
    /// A call whose answer is only a status.
    public static func action(
        _ method: Method = .post, _ path: String, body: [String: JSONValue]? = [:], requiresSession: Bool = true
    ) -> Endpoint<Void> {
        Endpoint(method, path, body: method == .post ? (body ?? [:]) : nil, requiresSession: requiresSession) { _ in () }
    }
}

/// Gives the top-level object of an answer to lenient readers.
struct ResponseReader: Decodable {
    let object: JSONObject

    init(from decoder: Decoder) throws {
        object = try decoder.container(keyedBy: AnyKey.self)
    }

    static func decode(_ data: Data) throws -> JSONObject {
        try JSONDecoder().decode(ResponseReader.self, from: data).object
    }
}

/// Builds API paths: global calls live under /g/s, community calls under /x{ndcId}/s.
public enum APIPath {
    public static func scope(_ ndcId: Int) -> String { ndcId == 0 ? "/g/s" : "/x\(ndcId)/s" }
}
