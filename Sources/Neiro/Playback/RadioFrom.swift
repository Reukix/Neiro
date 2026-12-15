extension Player {
    /// Where Autoplay's songs come from: a song's radio, or the next page of the radio it's on.
    enum RadioFrom: Hashable, Sendable {
        case song(String)
        case more(String)
    }

    /// A page of a radio, and its next one (nil at the end).
    struct RadioSongs: Sendable {
        var items: [QueueItem]
        var more: String?
    }
}
