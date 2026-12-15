import Foundation
import Testing
@testable import Neiro

/// Settings › Advanced's diagnostic report: what the log never keeps, songs shown or numbered, the log kept to
/// 3 days and 5 MB, the report's keys in order.
struct DiagnosticsTests {
    @Test func linesKeepNothingThatSaysWhoYouAre() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "neiro-diagnostics-\(UUID()).log")
        defer { try? FileManager.default.removeItem(at: file) }
        let log = DiagnosticLog(file: file)
        log.setSecrets(["Jane Doe", "@janedoe", "UCxyz", "ab"])
        log.write("""
        signed in as Jane Doe (@janedoe, UCxyz) <jane.doe@example.com>, saved \(NSHomeDirectory())/Music/a.m4a, \
        got https://rr1.googlevideo.com/videoplayback?ip=1.2.3.4&sig=abc, renamed VLPLabcdefghijklmnopqrstuv
        two lines, ab
        """)
        let lines = await log.lines()
        #expect(lines.count == 1)
        let expected = """
        signed in as [account] ([account], [account]) <[email]>, saved ~/Music/a.m4a, \
        got https://rr1.googlevideo.com/videoplayback renamed [playlist] two lines, ab
        """
        #expect(lines[0].dropFirst(24) == expected)   // a URL goes to its first space: googlevideo queries have commas
        #expect(await log.size().lines == 1)
    }

    @Test func songsAreShownOrNumbered() {
        let text = "start \(loggedSong("Live [2024]", "abcdefghijk")), next \(loggedSong("B", "bbbbbbbbbbb")), "
            + "again \(loggedSong(nil, "abcdefghijk"))"
        #expect(DiagnosticLog.songs(in: text, titles: true)
            == "start Live [2024] [abcdefghijk], next B [bbbbbbbbbbb], again [abcdefghijk]")
        #expect(DiagnosticLog.songs(in: text, titles: false) == "start [song 1], next [song 2], again [song 1]")
    }

    @Test func theLogKeepsThreeDaysAndItsSize() {
        let text = "2026-12-09 23:59:59.999 old\n2026-12-10 10:00:00.000 kept\n2026-12-12 08:00:00.000 newest\n"
        #expect(DiagnosticLog.trimmed(text, cutoff: "2026-12-10 09:00:00.000")
            == "2026-12-10 10:00:00.000 kept\n2026-12-12 08:00:00.000 newest\n")
        #expect(DiagnosticLog.trimmed(text, cutoff: "2026-12-01", maxBytes: 40) == "2026-12-12 08:00:00.000 newest\n")
    }

    @Test func reportKeysKeepTheirOrder() {
        let json: JSONValue = ["report": "Neiro diagnostics", "app": ["version": "0.0.17", "beta": false],
                               "log": ["a \"quoted\" line", .number(1.5)], "player": .null]
        #expect(json.rendered() == """
        {
          "report": "Neiro diagnostics",
          "app": {
            "version": "0.0.17",
            "beta": false
          },
          "log": [
            "a \\"quoted\\" line",
            1.5
          ],
          "player": null
        }
        """)
    }
}
