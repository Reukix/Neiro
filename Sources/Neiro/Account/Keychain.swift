import Foundation

/// Stores account sessions in a user-only (0600) JSON file under Application Support, avoiding
/// macOS Keychain re-authorization prompts after every ad-hoc rebuild.
enum Keychain {
    private static let lock = NSLock()
    /// Separated by bundle id so `Neiro` and `Neiro-dev` never overwrite each other's sessions.
    private static let service = Bundle.main.bundleIdentifier ?? "dev.neiro.macos"
    static let defaultFile: URL = URL.applicationSupportDirectory
        .appending(path: "Neiro/sessions-\(service).json")

    static func string(for key: String, in file: URL = defaultFile) -> String? {
        lock.withLock {
            readAll(from: file)[key]
        }
    }

    /// Saves `value`, or deletes the entry when it's nil.
    @discardableResult
    static func set(_ value: String?, for key: String, in file: URL = defaultFile) -> Bool {
        lock.withLock {
            var store = readAll(from: file)
            if let value {
                store[key] = value
            } else {
                store.removeValue(forKey: key)
            }
            return writeAll(store, to: file)
        }
    }

    private static func readAll(from file: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: file),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return dict
    }

    private static func writeAll(_ store: [String: String], to file: URL) -> Bool {
        let fm = FileManager.default
        let folder = file.deletingLastPathComponent()
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            if store.isEmpty {
                if fm.fileExists(atPath: file.path(percentEncoded: false)) {
                    try fm.removeItem(at: file)
                }
                return true
            }
            let data = try JSONEncoder().encode(store)
            try data.write(to: file, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path(percentEncoded: false))
            return true
        } catch {
            return false
        }
    }
}
