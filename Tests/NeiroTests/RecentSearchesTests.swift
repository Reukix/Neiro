import Foundation
import Testing
@testable import Neiro

@MainActor
struct RecentSearchesTests {
    /// Newest first, five at most, a search run again moves up rather than repeating, and typing
    /// narrows them to those with the typed text in them. Kept per account, across launches.
    @Test func newestFirstAndNarrowedByTyping() throws {
        let database = try AppDatabase()
        let recent = RecentSearches()
        recent.load(from: database)
        for query in ["bonobo", "Marsh", "einaudi", " ", "queen", "daft punk", "MARSH ", "air"] {
            recent.add(query)
        }
        #expect(recent.matching("") == ["air", "MARSH", "daft punk", "queen", "einaudi"])
        #expect(recent.matching("mar") == ["MARSH"])
        #expect(recent.matching("x").isEmpty)

        let reopened = RecentSearches()
        reopened.load(from: database)
        #expect(reopened.matching("") == recent.matching(""), "they're there after a relaunch")
        reopened.scope(to: "another account")
        #expect(reopened.matching("").isEmpty, "another account has its own")

        reopened.add("Beyoncé")
        reopened.add("BEYONCÉ")
        let again = RecentSearches()
        again.load(from: database)
        again.scope(to: "another account")
        #expect(again.matching("") == ["BEYONCÉ"], "once, whatever the case, past ASCII too")
    }
}
