import Foundation

extension AminoClient {
    /// A YouTube video for a screening room. The first ask queues a download on the server
    /// (`.pending`); ask again every few seconds until it's `.ready`.
    public func youTubeVideo(id videoId: String) async throws -> YouTubeVideo {
        try await perform(.field("/g/s/media/youtube/\(videoId)", key: "youtube"))
    }
}
