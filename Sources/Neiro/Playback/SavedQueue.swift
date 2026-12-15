import Foundation

/// What was playing at quit: the queue, the song and where in it. Neiro opens on it, paused.
struct SavedQueue: Equatable {
    var items: [QueueItem]
    var index: Int
    var position: Double
    var source: String?
}
