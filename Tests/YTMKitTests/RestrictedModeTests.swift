import Foundation
import Testing
@testable import YTMKit

@Suite struct RestrictedMode {
    /// Restricted Mode rides in the context's `user`, as youtube.com sends it; off, there's no `user` at all.
    @Test func safetyModeInContext() throws {
        let web = WebConfig(version: "1.2", visitorData: "VD", fetchedAt: .now)
        var context = RequestContext(hl: "en", gl: "US", timeZone: .gmt)
        let plain = YTMClient.innerTubeRequest("search", ["query": "q"], web: web, context: context)
        #expect(try JSON(data: try #require(plain.httpBody))["context"]["user"] == .null)

        context.restricted = true
        let restricted = YTMClient.innerTubeRequest("search", ["query": "q"], web: web, context: context)
        let body = try JSON(data: try #require(restricted.httpBody))
        #expect(body["context"]["user"]["enableSafetyMode"] == true)
        #expect(body["context"]["client"]["clientName"] == "WEB_REMIX")
    }
}
