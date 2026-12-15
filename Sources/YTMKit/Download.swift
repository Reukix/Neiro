import Foundation

public enum DownloadError: Error, Sendable, Hashable, LocalizedError {
    /// Live, or only offered as HLS on this network (googlevideo's 1 MiB cut-off): no file to keep.
    case streamOnly
    /// googlevideo stopped sending the file, or sent another one, part way.
    case interrupted

    public var errorDescription: String? {
        switch self {
        case .streamOnly:
            String(localized: "YouTube only streams this one here (a live stream, or no file it will hand over), so it can't be downloaded.", bundle: .main)
        case .interrupted:
            String(localized: "YouTube stopped sending the file part way. Try again later.", bundle: .main)
        }
    }
}

/// Downloads: the audio file itself, not HLS. googlevideo throttles or cuts off a big read in one
/// go, so it comes in a few MiB at a time.
extension YTMClient {
    static let chunkSize: Int64 = 4 << 20

    /// The byte ranges to fetch a `length`-byte file in, in order.
    static func chunks(length: Int64, size: Int64 = chunkSize) -> [ClosedRange<Int64>] {
        stride(from: 0, to: length, by: Int(size)).map { $0...(min($0 + size, length) - 1) }
    }

    /// Fetches `videoID`'s audio file into `file` as YouTube serves it (fragmented MP4), calling
    /// `progress` with the share done after each chunk. A chunk that fails is tried once more from
    /// a freshly resolved URL, as is one whose URL is about to expire.
    @concurrent
    public nonisolated func downloadAudio(videoID: String, to file: URL,
                                          progress: @Sendable (Double) -> Void) async throws -> ResolvedStream {
        var stream = try await downloadableFile(videoID)
        let length = stream.contentLength ?? 0
        guard FileManager.default.createFile(atPath: file.path(percentEncoded: false), contents: nil) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: file])
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        for range in Self.chunks(length: length) {
            if let expiry = stream.expiresAt, expiry < .now.addingTimeInterval(60) {
                stream = try await downloadableFile(videoID, length: length)
            }
            let data: Data
            do {
                data = try await chunk(range, of: stream.url)
            } catch {
                try Task.checkCancellation()
                stream = try await downloadableFile(videoID, length: length)
                data = try await chunk(range, of: stream.url)
            }
            try handle.write(contentsOf: data)
            progress(Double(range.upperBound + 1) / Double(length))
        }
        return stream
    }

    /// The file to download, resolved; `length`, when given, is the one already part-fetched.
    private func downloadableFile(_ videoID: String, length: Int64? = nil) async throws -> ResolvedStream {
        let stream = try await resolveStream(videoID: videoID)
        guard !stream.isHLS, let size = stream.contentLength, size > 0 else { throw DownloadError.streamOnly }
        if let length, size != length { throw DownloadError.interrupted }
        return stream
    }

    nonisolated private func chunk(_ range: ClosedRange<Int64>, of url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpShouldHandleCookies = false
        request.setValue("bytes=\(range.lowerBound)-\(range.upperBound)", forHTTPHeaderField: "Range")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 206,
              Int64(data.count) == range.upperBound - range.lowerBound + 1 else { throw DownloadError.interrupted }
        return data
    }
}
