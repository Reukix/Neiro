import Foundation
import Testing
@testable import Neiro

struct DownloadTests {
    @Test func theIndexRoundTripsAndForgetsFilesDeletedInFinder() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "neiro-index-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let kept = folder.appending(path: "Kept.m4a"), deleted = folder.appending(path: "Deleted.m4a")
        try Data([1, 2, 3]).write(to: kept)

        var index = DownloadIndex()
        index.songs["a"] = DownloadedSong(videoID: "a", title: "Kept", artist: "Marsh", album: "Endless",
                                          artworkURL: URL(string: "https://lh3.googleusercontent.com/x=w120-h120"),
                                          duration: 241, file: kept, size: 3, loudnessDb: -2.5)
        index.songs["b"] = DownloadedSong(videoID: "b", title: "Deleted", artist: "Marsh", file: deleted, size: 9)
        index.songs["c"] = DownloadedSong(videoID: "c", title: "Queued", artist: "Bonobo")
        index.items = [
            DownloadItem(id: "MPREb_1", kind: .album, title: "Endless", subtitle: "Marsh", videoIDs: ["a", "b"]),
            DownloadItem(id: "b", kind: .song, title: "Deleted", subtitle: "Marsh", videoIDs: ["b"]),
            DownloadItem(id: "VLPL1", kind: .playlist, title: "Late night", subtitle: "", videoIDs: ["c"]),
        ]
        let url = folder.appending(path: "Neiro/downloads.json")
        try index.write(to: url)
        #expect(DownloadIndex.read(from: url) == index)

        index.dropMissingFiles()
        #expect(Set(index.songs.keys) == ["a", "c"], "a song still downloading has no file yet, and stays")
        #expect(index.items.map(\.id) == ["MPREb_1", "VLPL1"], "a row left empty goes")
        #expect(index.items[0].videoIDs == ["a"])
        #expect(DownloadIndex.read(from: folder.appending(path: "missing.json")) == DownloadIndex())
    }

    @Test func rowsSayWhatTheyAre() {
        #expect(DownloadItem(id: "x", kind: .album, title: "Endless", subtitle: "Marsh",
                             videoIDs: (1...11).map(String.init)).summary == "Album · Marsh · 11 songs")
        #expect(DownloadItem(id: "x", kind: .playlist, title: "Mix", subtitle: "",
                             videoIDs: ["a"]).summary == "Playlist · 1 song")
        #expect(DownloadItem(id: "x", kind: .song, title: "Woven Song", subtitle: "Ólafur Arnalds",
                             videoIDs: ["x"]).summary == "Song · Ólafur Arnalds")
    }

    @Test func filesAreLaidOutByArtistAndAlbumWithSafeNames() {
        let folder = URL(filePath: "/Users/me/Music/Neiro", directoryHint: .isDirectory)
        #expect(SongDownload.destination(in: folder, artist: "Queen", album: "A Night at the Opera",
                                         title: "Bohemian Rhapsody").path(percentEncoded: false)
                == "/Users/me/Music/Neiro/Queen/A Night at the Opera/Bohemian Rhapsody.m4a")
        #expect(SongDownload.destination(in: folder, artist: "AC/DC", album: nil, title: "Back: In Black")
                    .path(percentEncoded: false) == "/Users/me/Music/Neiro/AC_DC/Singles/Back_ In Black.m4a")

        #expect(SongDownload.safeName("  ..hidden  ") == "hidden")
        #expect(SongDownload.safeName("Line\none\t") == "Line one")
        #expect(SongDownload.safeName("../..") == "_..", "no climbing out of the folder")
        #expect(SongDownload.safeName("   ") == "Unknown")
        let long = SongDownload.safeName(String(repeating: "音", count: 120))   // 3 bytes each
        #expect(long.utf8.count <= 200 && long.allSatisfy { $0 == "音" })
    }
}
