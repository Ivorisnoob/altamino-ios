import Foundation
import os

/// A small debug log. Lines go to the system log (Console.app, subsystem top.altamino.app) and to
/// a file in Caches that Settings can share, so problems on a phone can be read back later.
public enum DebugLog {
    public static let fileURL: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("altamino-debug.log")
    private static let queue = DispatchQueue(label: "top.altamino.debuglog")
    private static let maxBytes = 512 * 1024

    public static func log(_ category: String, _ message: String) {
        Logger(subsystem: "top.altamino.app", category: category).notice("\(message, privacy: .public)")
        let line = "\(Date().formatted(.iso8601.time(includingFractionalSeconds: true))) [\(category)] \(message)\n"
        queue.async { append(line) }
    }

    public static func clear() {
        queue.async { try? FileManager.default.removeItem(at: fileURL) }
    }

    private static func append(_ line: String) {
        let data = Data(line.utf8)
        guard let handle = try? FileHandle(forWritingTo: fileURL) else {
            try? data.write(to: fileURL)
            return
        }
        defer { try? handle.close() }
        let end = (try? handle.seekToEnd()) ?? 0
        if end > UInt64(maxBytes), let old = try? Data(contentsOf: fileURL) {
            // Keep the newer half.
            try? (old.suffix(maxBytes / 2) + data).write(to: fileURL)
            return
        }
        try? handle.write(contentsOf: data)
    }
}
