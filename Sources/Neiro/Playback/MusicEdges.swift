import Accelerate
import AVFoundation
import YTMKit

/// Smart crossfade: where a song's music really starts and ends, found by decoding its first 10 or last
/// 30 seconds and looking for the first or last 50 ms louder than −50 dBFS.
enum MusicEdges {
    /// Seconds into the song where its music ends (`atEnd`) or starts; nil where it can't tell, as for
    /// an HLS stream or a file whose bytes won't come. Off the main actor: it downloads and decodes.
    @concurrent nonisolated static func find(_ stream: ResolvedStream, atEnd: Bool) async -> Double? {
        let seconds: Double = atEnd ? 30 : 10
        if stream.url.isFileURL {   // a download: read it where it is
            let length = if let known = stream.duration { known } else {
                try? await AVURLAsset(url: stream.url).load(.duration).seconds
            }
            guard let length, length > 0 else { return nil }
            let from = atEnd ? max(0, length - seconds) : 0
            let range = CMTimeRange(start: CMTime(seconds: from, preferredTimescale: 600),
                                    duration: CMTime(seconds: seconds, preferredTimescale: 600))
            return await edge(in: stream.url, startsAt: nil, range: range, atEnd: atEnd)
        }
        guard let clip = await ytm.clip(of: stream, seconds: seconds, atEnd: atEnd) else { return nil }
        let file = URL.temporaryDirectory.appending(path: "neiro-edge-\(UUID().uuidString).mp4")
        guard (try? clip.data.write(to: file)) != nil else { return nil }
        defer { try? FileManager.default.removeItem(at: file) }
        return await edge(in: file, startsAt: clip.startsAt, range: nil, atEnd: atEnd)
    }

    /// Decodes `file` (or `range` of it) and finds its edge. A clip's own clock may start anywhere, so its
    /// times count from its first sample, at `startsAt` seconds into the song.
    private nonisolated static func edge(in file: URL, startsAt: Double?, range: CMTimeRange?,
                                         atEnd: Bool) async -> Double? {
        let asset = AVURLAsset(url: file)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else { return nil }
        if let range { reader.timeRange = range }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
        ])
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }
        var samples: [Float] = [], rate = 0.0, channels = 1, firstTime: Double?
        while let buffer = output.copyNextSampleBuffer() {
            if firstTime == nil, let format = buffer.formatDescription?.audioStreamBasicDescription {
                firstTime = buffer.presentationTimeStamp.seconds
                rate = format.mSampleRate
                channels = max(1, Int(format.mChannelsPerFrame))
            }
            guard let data = try? buffer.dataBuffer?.dataBytes() else { continue }
            data.withUnsafeBytes { samples.append(contentsOf: $0.bindMemory(to: Float.self)) }
        }
        guard reader.status == .completed, rate > 0, let firstTime,
              let loud = loudSpan(samples, channels: channels, rate: rate) else { return nil }
        return (startsAt ?? firstTime) + (atEnd ? loud.upperBound : loud.lowerBound)
    }

    /// From the start of the first 50 ms window louder than −50 dBFS (RMS) to the end of the last, in
    /// seconds into interleaved `samples`; nil if it's all quieter than that.
    static func loudSpan(_ samples: [Float], channels: Int, rate: Double) -> ClosedRange<Double>? {
        let frames = max(1, Int(rate * 0.05)), size = frames * channels
        let floor: Float = 0.003_162   // −50 dBFS
        var first: Int?, last: Int?
        for (n, at) in stride(from: 0, to: samples.count, by: size).enumerated() {
            let window = samples[at..<min(at + size, samples.count)]
            guard vDSP.sumOfSquares(window) / Float(window.count) > floor * floor else { continue }
            first = first ?? n
            last = n
        }
        guard let first, let last else { return nil }
        let window = Double(frames) / rate, length = Double(samples.count / channels) / rate
        return Double(first) * window...min(Double(last + 1) * window, length)
    }
}
