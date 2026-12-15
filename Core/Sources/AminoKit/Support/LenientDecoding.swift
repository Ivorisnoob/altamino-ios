import Foundation

/// A string coding key, so models can read any field.
struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int?
    init(_ string: String) { stringValue = string }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { stringValue = String(intValue); self.intValue = intValue }
}

typealias JSONObject = KeyedDecodingContainer<AnyKey>

/// Lenient readers: a missing or mistyped field gives nil instead of failing the whole object.
/// The server is a reimplementation of Amino's API and field types are not always consistent.
extension KeyedDecodingContainer where K == AnyKey {
    func value<T: Decodable>(_ key: String, _ type: T.Type = T.self) -> T? {
        (try? decodeIfPresent(T.self, forKey: AnyKey(key))) ?? nil
    }
    func string(_ key: String) -> String? { value(key, String.self) }
    func nonEmptyString(_ key: String) -> String? {
        guard let s = string(key), !s.isEmpty else { return nil }
        return s
    }
    func int(_ key: String) -> Int? {
        if let i = value(key, Int.self) { return i }
        if let d = value(key, Double.self) { return Int(exactly: d.rounded()) }
        if let s = value(key, String.self) { return Int(s) }
        return nil
    }
    func double(_ key: String) -> Double? {
        value(key, Double.self) ?? value(key, String.self).flatMap(Double.init)
    }
    func bool(_ key: String) -> Bool? {
        value(key, Bool.self) ?? int(key).map { $0 != 0 }
    }
    func url(_ key: String) -> URL? {
        guard let s = nonEmptyString(key) else { return nil }
        return URL(string: s)
    }
    func date(_ key: String) -> Date? { string(key).flatMap(AminoDate.parse) }
    func object(_ key: String) -> JSONObject? {
        try? nestedContainer(keyedBy: AnyKey.self, forKey: AnyKey(key))
    }
    func media(_ key: String) -> [MediaItem] { value(key, LossyArray<MediaItem>.self)?.items ?? [] }
    func list<T: Decodable>(_ key: String, of type: T.Type = T.self) -> [T] {
        value(key, LossyArray<T>.self)?.items ?? []
    }
}

/// The server's timestamps: "2026-12-15T17:54:40Z", sometimes with fractional seconds.
public enum AminoDate {
    private static let plain = Date.ISO8601FormatStyle()
    private static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    public static func parse(_ string: String) -> Date? {
        (try? plain.parse(string)) ?? (try? fractional.parse(string))
    }

    public static func format(_ date: Date) -> String {
        plain.format(date)
    }
}

/// Decodes the elements it can and skips the rest, so one odd item can't empty a list.
struct LossyArray<T: Decodable>: Decodable {
    var items: [T]

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var out: [T] = []
        if let count = container.count { out.reserveCapacity(count) }
        while !container.isAtEnd {
            if let item = try? container.decode(T.self) {
                out.append(item)
            } else if (try? container.decode(JSONValue.self)) == nil {
                break // can't step past it; stop rather than loop
            }
        }
        items = out
    }
}
