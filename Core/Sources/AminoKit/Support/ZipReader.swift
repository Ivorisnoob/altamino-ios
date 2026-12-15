import Compression
import Foundation

/// Reads files out of a small zip archive (stored or deflated entries). Enough for chat bubble packs.
public struct ZipReader: Sendable {
    public let entries: [String: Data]

    public init(_ data: Data) throws {
        let bytes = [UInt8](data)
        func u16(_ i: Int) -> Int { i + 1 < bytes.count ? Int(bytes[i]) | Int(bytes[i + 1]) << 8 : 0 }
        func u32(_ i: Int) -> Int { i + 3 < bytes.count ? u16(i) | u16(i + 2) << 16 : 0 }

        // End of central directory: signature 0x06054b50, searched from the end (a comment may follow it).
        var eocd = -1
        var i = bytes.count - 22
        while i >= max(0, bytes.count - 65_557) {
            if u32(i) == 0x0605_4B50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw AminoError(.decoding, message: "Not a zip file.") }
        let count = u16(eocd + 10)
        var offset = u32(eocd + 16)
        var entries: [String: Data] = [:]
        for _ in 0..<count {
            guard offset + 46 <= bytes.count, u32(offset) == 0x0201_4B50 else { break }
            let method = u16(offset + 10)
            let compressedSize = u32(offset + 20)
            let size = u32(offset + 24)
            let nameLength = u16(offset + 28)
            let extraLength = u16(offset + 30)
            let commentLength = u16(offset + 32)
            let localHeader = u32(offset + 42)
            let name = String(decoding: bytes[(offset + 46)..<min(bytes.count, offset + 46 + nameLength)], as: UTF8.self)
            offset += 46 + nameLength + extraLength + commentLength

            guard localHeader + 30 <= bytes.count, u32(localHeader) == 0x0403_4B50 else { continue }
            let start = localHeader + 30 + u16(localHeader + 26) + u16(localHeader + 28)
            guard start + compressedSize <= bytes.count, !name.hasSuffix("/") else { continue }
            let raw = Data(bytes[start..<(start + compressedSize)])
            switch method {
            case 0:
                entries[name] = raw
            case 8:
                if let inflated = Self.inflate(raw, size: size) { entries[name] = inflated }
            default:
                continue
            }
        }
        self.entries = entries
    }

    /// Raw DEFLATE (what zip uses); Apple's COMPRESSION_ZLIB is exactly that.
    private static func inflate(_ data: Data, size: Int) -> Data? {
        guard size > 0, size < 50_000_000 else { return size == 0 ? Data() : nil }
        guard !data.isEmpty else { return nil }
        var output = Data(count: size)
        let written = output.withUnsafeMutableBytes { dst in
            data.withUnsafeBytes { src in
                compression_decode_buffer(
                    dst.bindMemory(to: UInt8.self).baseAddress!, size,
                    src.bindMemory(to: UInt8.self).baseAddress!, data.count,
                    nil, COMPRESSION_ZLIB)
            }
        }
        return written == size ? output : nil
    }

    /// The first entry whose name ends with `suffix` (packs sometimes nest files in a folder).
    public func file(endingWith suffix: String) -> Data? {
        entries[suffix] ?? entries.first { $0.key.hasSuffix("/" + suffix) || $0.key == suffix }?.value
    }
}
