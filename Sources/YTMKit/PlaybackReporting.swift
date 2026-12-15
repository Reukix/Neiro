import Foundation

/// Where the signed-in web player tells YouTube a song played (its stats pings): what puts the
/// song in the account's History and feeds its recommendations.
public struct PlaybackTracking: Sendable, Hashable {
    let playback: URL
    let watchtime: URL?
}

extension YTMClient {
    static func tracking(_ player: JSON) -> PlaybackTracking? {
        let urls = player["playbackTracking"]
        guard let playback = urls["videostatsPlaybackUrl"]["baseUrl"].string.flatMap(URL.init(string:)) else {
            return nil
        }
        return PlaybackTracking(playback: playback,
                                watchtime: urls["videostatsWatchtimeUrl"]["baseUrl"].string.flatMap(URL.init(string:)))
    }

    /// Tells YouTube `played` seconds of the song have played, as the web player does: the song
    /// goes into the account's History. Does nothing signed out.
    public func reportPlayback(_ tracking: PlaybackTracking, played: TimeInterval) async throws {
        guard let auth else { return }
        // A client playback nonce, as base.js makes them: 16 of these 64 characters.
        let alphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        let cpn = String((0..<16).map { _ in alphabet.randomElement()! })
        let pings = [Self.ping(tracking.playback, cpn: cpn, played: played),
                     tracking.watchtime.flatMap { Self.ping($0, cpn: cpn, played: played, watched: true) }]
        for url in pings.compactMap(\.self) {
            var request = URLRequest(url: url, timeoutInterval: 15)
            request.httpShouldHandleCookies = false
            request.setValue(ClientProfile.webRemix.userAgent, forHTTPHeaderField: "User-Agent")
            for header in ["Origin", "X-Origin"] {
                request.setValue(ClientProfile.musicOrigin, forHTTPHeaderField: header)
            }
            request.setValue(ClientProfile.musicOrigin + "/", forHTTPHeaderField: "Referer")
            for (name, value) in try await auth.headers(origin: ClientProfile.webRemix.origin) {
                request.setValue(value, forHTTPHeaderField: name)
            }
            let (_, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw YTMError.badResponse("not HTTP") }
            await auth.received(http)
            guard (200..<300).contains(http.statusCode) else {
                throw YTMError.http(status: http.statusCode, message: "")
            }
        }
    }

    /// A stats URL with this play's nonce and position (`cmt`); a watchtime one also with the
    /// stretch watched (`st`–`et`). `c` says it's YouTube Music's web player: the URL doesn't, and
    /// without it the play isn't YouTube Music's, so it never shows in its History.
    static func ping(_ base: URL, cpn: String, played: TimeInterval, watched: Bool = false) -> URL? {
        guard var parts = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return nil }
        let at = String(format: "%.3f", played)
        var set = ["ver": "2", "c": ClientProfile.webRemix.name, "cpn": cpn, "cmt": at]
        if watched { set.merge(["st": "0", "et": at]) { $1 } }
        parts.queryItems = (parts.queryItems ?? []).filter { set[$0.name] == nil }
            + set.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return parts.url
    }
}
