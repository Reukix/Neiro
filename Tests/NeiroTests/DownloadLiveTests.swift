import AVFoundation
import Foundation
import Testing
import YTMKit
@testable import Neiro

/// Downloads one public song end to end, anonymously (a client with no session, no cookies), into
/// a temporary folder it deletes after. Opt-in: `NEIRO_LIVE=1 swift test`.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["NEIRO_LIVE"] == "1"), .serialized)
struct DownloadLiveTests {
    let client = YTMClient(timeZone: .gmt)

    @Test func downloadsASongThatPlaysOffline() async throws {
        let track = try #require(try await client.search("bohemian rhapsody queen", filter: .songs)
            .sections.flatMap(\.items).compactMap(\.track).first { $0.videoID == "BSTsnWoslP4" })
        let folder = FileManager.default.temporaryDirectory.appending(path: "neiro-live-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }

        let job = SongDownload(song: DownloadedSong(track), albumArtist: "Queen", folder: folder, lyrics: true)
        let began = Date.now
        let song = try await job.run(client: client) { _ in }
        let seconds = Date.now.timeIntervalSince(began)
        let file = try #require(song.file)
        let size = song.size ?? 0
        print(String(format: "downloaded %@ in %.1fs: %@, %.1f MB/s", file.path(percentEncoded: false), seconds,
                     size.formatted(.byteCount(style: .file)), Double(size) / seconds / 1e6))
        let album = try #require(track.album?.name)
        #expect(file.path(percentEncoded: false).hasSuffix("Queen/\(album)/Bohemian Rhapsody.m4a"))

        let afinfo = Process()
        afinfo.executableURL = URL(filePath: "/usr/bin/afinfo")
        afinfo.arguments = [file.path(percentEncoded: false)]
        try afinfo.run()
        afinfo.waitUntilExit()
        #expect(afinfo.terminationStatus == 0)

        let asset = AVURLAsset(url: file)
        let duration = try await asset.load(.duration).seconds
        #expect(abs(duration - 354) < 2, "the real length, not twice it: \(duration)")
        let metadata = try await asset.load(.metadata)
        let title = try await AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .iTunesMetadataSongName)
            .first?.load(.stringValue)
        #expect(title == "Bohemian Rhapsody")
        #expect(!AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .iTunesMetadataCoverArt).isEmpty)
        let lyrics = try await AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .iTunesMetadataLyrics)
            .first?.load(.stringValue)
        print("lyrics: \(lyrics?.count ?? 0) characters")

        // And the app's player plays it from the file, as it would offline.
        let local = ResolvedStream.local(file, duration: song.duration, loudnessDb: song.loudnessDb)
        let player = Player { _ in local }
        player.volume = 0
        player.play([QueueItem(videoID: track.videoID, title: track.title, artist: "Queen")])
        let deadline = Date.now.addingTimeInterval(10)
        while player.position < 0.5, Date.now < deadline { try await Task.sleep(for: .milliseconds(100)) }
        #expect(player.position >= 0.5 && player.lastError == nil)
        player.togglePlay()
    }
}
