import YTMKit

/// A song table's row. A playlist's row is its entry, which stays with the song as it moves; any other list's is
/// its place and the song, as a list can hold a song twice. A row chosen stays chosen as more of the list loads
/// below it.
struct SongRow: Identifiable {
    struct Place: Hashable {
        let key: String
    }

    let index: Int
    let track: Track

    var id: Place { Place(key: track.setVideoID ?? "\(index) \(track.videoID)") }
}
