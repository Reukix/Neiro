import Foundation

/// A song in a log line: the diagnostic report shows it as it is, or as [song 1], [song 2]… with Settings ›
/// Advanced › Include song titles off (`DiagnosticLog.songs`).
func loggedSong(_ title: String?, _ videoID: String) -> String {
    "‹\(title.map { "\($0) " } ?? "")[\(videoID)]›"
}

extension QueueItem {
    /// The song in a log line (`loggedSong`).
    var logged: String { loggedSong(title, videoID) }
}

/// The diagnostic log Settings › Advanced reports from: devLog's lines, release builds too, each redacted and
/// appended to Application Support/Neiro/Logs/<bundle id>.log, which keeps the last 3 days, at most 5 MB. All of it
/// (the redaction, the file, the reads) happens on one utility queue: a line costs its caller a hand-off. A serial
/// queue rather than an actor, as lines must land in the order they're logged, which separate Tasks don't promise.
final class DiagnosticLog: @unchecked Sendable {   // its state is touched on `queue` alone
    /// Only Neiro's own bundles keep one: not `swift run`, not the tests. The dev app's is its own file, so the
    /// two apps running at once don't write over each other.
    static let shared = DiagnosticLog(file: Bundle.main.bundleIdentifier.flatMap { id in
        id.hasPrefix("dev.neiro.macos") ? URL.applicationSupportDirectory.appending(path: "Neiro/Logs/\(id).log") : nil
    })
    static let keptDays = 3
    static let keptBytes = 5 << 20

    private let file: URL?
    private let queue = DispatchQueue(label: "neiro.diagnostics", qos: .utility)
    private var handle: FileHandle?
    private var secrets: [String] = []
    private let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter
    }()

    init(file: URL?) { self.file = file }

    func write(_ text: String, at date: Date = .now) {
        guard file != nil else { return }
        queue.async { self.append(text, at: date) }
    }

    /// What would say who's signed in (the saved accounts' names, handles and IDs): no line keeps them.
    func setSecrets(_ secrets: [String]) {
        let kept = Set(secrets.filter { $0.count >= 3 }).sorted { $0.count > $1.count }   // "Jane Doe" before "Jane"
        queue.async { self.secrets = kept }
    }

    /// The last `count` lines, or all of them for nil; oldest first.
    func lines(last count: Int? = nil) async -> [String] {
        await onQueue {
            let lines = self.text().split(separator: "\n")
            return (count.map { lines.suffix($0) } ?? lines[...]).map(String.init)
        }
    }

    /// How many lines the log has, and its size in bytes.
    func size() async -> (lines: Int, bytes: Int) {
        await onQueue {
            let data = self.contents()
            return (data.count { $0 == UInt8(ascii: "\n") }, data.count)
        }
    }

    private func onQueue<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        await withCheckedContinuation { done in queue.async { done.resume(returning: work()) } }
    }

    private func contents() -> Data { file.flatMap { try? Data(contentsOf: $0) } ?? Data() }

    /// Read leniently: one bad byte (a line cut short by a crash) mustn't make the whole log unreadable.
    private func text() -> String {
        String(decoding: contents(), as: UTF8.self)   // swiftlint:disable:this optional_data_string_conversion
    }

    private func append(_ text: String, at date: Date) {
        if handle == nil { handle = open() }
        let line = stamp.string(from: date) + " " + Self.redact(text, secrets: secrets).replacing("\n", with: " ")
        try? handle?.write(contentsOf: Data((line + "\n").utf8))
    }

    /// At the first line: the folder made, lines older than 3 days or past 5 MB dropped, the file opened at its end.
    private func open() -> FileHandle? {
        guard let file else { return nil }
        let folder = file.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let cutoff = stamp.string(from: .now.addingTimeInterval(-Double(Self.keptDays) * 86_400))
        let kept = Self.trimmed(text(), cutoff: cutoff)
        try? Data(kept.utf8).write(to: file, options: .atomic)
        let handle = try? FileHandle(forWritingTo: file)
        _ = try? handle?.seekToEnd()
        return handle
    }

    /// The log without its lines from before `cutoff` (a timestamp, as lines start), then its oldest lines until it's
    /// at most `maxBytes`.
    static func trimmed(_ text: String, cutoff: String, maxBytes: Int = keptBytes) -> String {
        var kept = text.split(separator: "\n").drop { $0 < cutoff }
        var bytes = kept.reduce(0) { $0 + $1.utf8.count + 1 }
        while bytes > maxBytes, let oldest = kept.popFirst() { bytes -= oldest.utf8.count + 1 }
        return kept.map { $0 + "\n" }.joined()
    }

    /// A line as it's written: a URL without its query (tokens, the IP address), the home folder as ~, no email
    /// address, no playlist of the user's (PL…), none of `secrets`.
    static func redact(_ text: String, secrets: [String]) -> String {
        var text = text
            .replacing(/(https?:\/\/[^\s?#]+)[?#][^\s›]*/) { String($0.1) }
            .replacing(NSHomeDirectory(), with: "~")
            .replacing(/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/, with: "[email]")
            .replacing(/\b(?:VL)?PL[A-Za-z0-9_-]{16,}/, with: "[playlist]")
        for secret in secrets { text = text.replacing(secret, with: "[account]") }
        return text
    }

    /// The songs `loggedSong` marked, as they are, or each as [song 1], [song 2]… in the order they first appear.
    static func songs(in text: String, titles: Bool) -> String {
        guard !titles else { return text.replacing(/‹([^›]*)›/) { String($0.1) } }
        var numbers: [Substring: Int] = [:]
        return text.replacing(/‹[^›]*?\[([A-Za-z0-9_-]+)\]›/) { match in
            let number = numbers[match.1, default: numbers.count + 1]
            numbers[match.1] = number
            return "[song \(number)]"
        }
    }
}
