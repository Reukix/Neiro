/// Settings › Lyrics › Source: which source is asked first. Synced lyrics from an available source
/// beat plain ones from the first.
public enum LyricsPreference: String, Sendable, CaseIterable {
    /// YouTube Music timed → NetEase → QQ Music → LRCLib → plain fallbacks.
    case automatic
    /// NetEase Cloud Music first, falling back to other sources.
    case netease
    /// QQ Music first, falling back to other sources.
    case qqMusic
    /// LRCLib first, falling back to other sources.
    case lrclib
    /// YouTube Music alone: timed, else plain.
    case youTubeMusic
}
