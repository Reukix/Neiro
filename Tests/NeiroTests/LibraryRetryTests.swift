import Testing
import YTMKit
@testable import Neiro

/// A library read at sign-in that YouTube Music fails: tried three times, then the alert says why.
@MainActor
struct LibraryRetryTests {
    @Test func triesAgainThenSucceeds() async {
        let account = Account()
        var tries = 0
        await account.retrying("load playlists", pause: .zero) {
            tries += 1
            if tries < 3 { throw YTMError.http(status: 500, message: "") }
        }
        #expect(tries == 3)
        #expect(account.problem == nil)
    }

    @Test func givesUpAfterThreeWithTheAlert() async {
        let account = Account()
        var tries = 0
        await account.retrying("load playlists", pause: .zero) {
            tries += 1
            throw YTMError.http(status: 500, message: "")
        }
        #expect(tries == 3)
        #expect(account.problem != nil)
    }
}
