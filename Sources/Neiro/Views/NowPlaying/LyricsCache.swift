import Foundation
import YTMKit

/// In-memory and on-disk LRU cache for fetched lyrics (`~/Library/Caches/Neiro/lyrics/`).
/// Positive hits persist across launches (14 days, capped at 300 entries); negative hits ("no lyrics")
/// stay in memory for the current session so skipping back and forth avoids redundant lookups.
actor LyricsCache {
    static let shared = LyricsCache()

    private struct DiskEntry: Codable {
        let savedAt: Date
        let lyrics: Lyrics
    }

    private struct MemoryEntry {
        let lyrics: Lyrics?
        let savedAt: Date
    }

    private let directory: URL
    private let ttl: TimeInterval
    private let maxMemoryEntries: Int
    private let maxDiskEntries: Int
    private var memory: [String: MemoryEntry] = [:]
    private var memoryOrder: [String] = []

    init(
        directory: URL? = nil,
        ttl: TimeInterval = 14 * 24 * 60 * 60,
        maxMemoryEntries: Int = 64,
        maxDiskEntries: Int = 300
    ) {
        if let directory {
            self.directory = directory
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.directory = caches.appending(path: "Neiro/lyrics", directoryHint: .isDirectory)
        }
        self.ttl = ttl
        self.maxMemoryEntries = maxMemoryEntries
        self.maxDiskEntries = maxDiskEntries
    }

    static func key(videoID: String, preference: LyricsPreference, preferTranslation: Bool) -> String {
        let suffix = preference == .automatic && preferTranslation ? "tr" : "std"
        return "v3_\(videoID)_\(preference.rawValue)_\(suffix)"
    }

    /// Returns `.some(lyrics)` on hit (including `.some(nil)` for an in-session negative hit),
    /// or `.none` when the cache has no valid entry and a network fetch is needed.
    func get(key: String, now: Date = .now) -> Lyrics?? {
        if let entry = memory[key] {
            if now.timeIntervalSince(entry.savedAt) <= ttl {
                touchMemory(key)
                return .some(entry.lyrics)
            }
            memory.removeValue(forKey: key)
            memoryOrder.removeAll { $0 == key }
        }

        let file = fileURL(for: key)
        guard let data = try? Data(contentsOf: file),
              let entry = try? JSONDecoder().decode(DiskEntry.self, from: data) else {
            return .none
        }
        if now.timeIntervalSince(entry.savedAt) > ttl {
            try? FileManager.default.removeItem(at: file)
            return .none
        }
        storeInMemory(entry.lyrics, savedAt: entry.savedAt, for: key)
        return .some(entry.lyrics)
    }

    func set(_ lyrics: Lyrics?, for key: String, now: Date = .now) {
        storeInMemory(lyrics, savedAt: now, for: key)
        guard let lyrics else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(DiskEntry(savedAt: now, lyrics: lyrics))
            try data.write(to: fileURL(for: key), options: .atomic)
            pruneDiskIfNeeded()
        } catch {
            // Disk caching is best-effort; memory cache still holds the entry.
        }
    }

    func clear() {
        memory.removeAll()
        memoryOrder.removeAll()
        try? FileManager.default.removeItem(at: directory)
    }

    private func storeInMemory(_ lyrics: Lyrics?, savedAt: Date, for key: String) {
        memory[key] = MemoryEntry(lyrics: lyrics, savedAt: savedAt)
        touchMemory(key)
        while memoryOrder.count > maxMemoryEntries {
            let oldest = memoryOrder.removeFirst()
            memory.removeValue(forKey: oldest)
        }
    }

    private func touchMemory(_ key: String) {
        memoryOrder.removeAll { $0 == key }
        memoryOrder.append(key)
    }

    private func fileURL(for key: String) -> URL {
        let safe = key.map { ch -> Character in
            ch.isASCII && (ch.isLetter || ch.isNumber || ch == "-" || ch == "_") ? ch : "_"
        }
        return directory.appending(path: String(safe) + ".json", directoryHint: .notDirectory)
    }

    private func pruneDiskIfNeeded() {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
        ), files.count > maxDiskEntries else { return }

        let sorted = files.sorted { a, b in
            let da = (try? a.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast
            let db = (try? b.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast
            return da < db
        }
        for url in sorted.prefix(files.count - maxDiskEntries) {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
