import Foundation
import Testing
@testable import Neiro

struct SessionStoreTests {
    @Test func savesReadsDeletesWithUserOnlyPermissions() throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "neiro-sessions-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "sessions.json")

        #expect(Keychain.string(for: "account-1", in: file) == nil)
        #expect(Keychain.set("SAPISID=abc", for: "account-1", in: file))
        #expect(Keychain.string(for: "account-1", in: file) == "SAPISID=abc")

        let attrs = try FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))
        let perms = attrs[.posixPermissions] as? Int
        #expect(perms == 0o600, "session file must be readable only by the current user")

        #expect(Keychain.set("SAPISID=xyz", for: "account-2", in: file))
        #expect(Keychain.string(for: "account-1", in: file) == "SAPISID=abc")
        #expect(Keychain.string(for: "account-2", in: file) == "SAPISID=xyz")

        #expect(Keychain.set(nil, for: "account-1", in: file))
        #expect(Keychain.string(for: "account-1", in: file) == nil)
        #expect(Keychain.string(for: "account-2", in: file) == "SAPISID=xyz")

        #expect(Keychain.set(nil, for: "account-2", in: file))
        #expect(!FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
    }
}
