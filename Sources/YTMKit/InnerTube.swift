import Foundation

// MARK: - Protocol facts (the part YouTube changes)

/// An InnerTube client the requests go out as. Keep in step with yt-dlp's
/// `INNERTUBE_CLIENTS` (`yt_dlp/extractor/youtube/_base.py`); the profiles below match it as
/// of Dec 2026.
struct ClientProfile: Sendable {
    /// `context.client.clientName`.
    let name: String
    /// `X-YouTube-Client-Name`.
    let id: Int
    let version: String
    let userAgent: String
    /// Device fields the app clients send in their context (empty for the web clients).
    var device: [String: JSON] = [:]
    /// Where the web clients' `/youtubei/v1` lives, and the origin their requests are signed for.
    var origin: String = ClientProfile.musicOrigin
    /// `context.client.platform` sent in InnerTube requests (`DESKTOP` for web, `TV` for TVHTML5, `MOBILE` for MWEB).
    var platform: String = "DESKTOP"
    /// Unique key for per-client `cutOff` caching when multiple profiles share a `clientName` (`TVHTML5`, `WEB`).
    var cacheKeyOverride: String?
    /// Player JS variant required by this client's `signatureTimestamp` and challenge solver.
    var solverVariant: ChallengeSolver.Variant = .standard

    var cacheKey: String { cacheKeyOverride ?? name }

    static let musicOrigin = "https://music.youtube.com"
    /// A current Safari on macOS. Safari still reports 10_15_7 whatever the macOS version.
    static let safariUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
        + "(KHTML, like Gecko) Version/26.0 Safari/605.1.15"
    /// Accepts cookie consent, so anonymous requests get content, not a consent page.
    static let consentCookie = "SOCS=CAISAiAD"

    /// music.youtube.com's own client. The live version is read from the site's `ytcfg`;
    /// this one is used until then, or when the page can't be read.
    static let webRemix = ClientProfile(name: "WEB_REMIX", id: 67, version: "1.20261130.07.00", userAgent: safariUA)

    /// www.youtube.com's web client: only for the Premium check (its top bar's logo).
    static let web = ClientProfile(name: "WEB", id: 1, version: "2.20260708.00.00", userAgent: safariUA,
                                   origin: "https://www.youtube.com")

    /// Downgraded TV HTML5 client (`yt-dlp` `tv_downgraded`, primary `_DEFAULT_AUTHED_CLIENTS`):
    /// supports account cookies, requires no GVS PO token even without Premium, uses 8-digit STS (`tcl`).
    static let tvDowngraded = ClientProfile(
        name: "TVHTML5", id: 7, version: "5.20260707",
        userAgent: "Mozilla/5.0 (ChromiumStylePlatform) Cobalt/Version",
        device: ["userAgent": "Mozilla/5.0 (ChromiumStylePlatform) Cobalt/Version"],
        origin: "https://www.youtube.com",
        platform: "TV",
        cacheKeyOverride: "TVHTML5_DOWNGRADED",
        solverVariant: .tcl
    )

    /// Samsung Smart TV HTML5 client (`yt-dlp` `tv_samsung`): supports account cookies, requires no
    /// GVS PO token even for non-Premium Google accounts, and uses the standard 5-digit STS player.
    static let tvSamsung = ClientProfile(
        name: "TVHTML5", id: 7, version: "5.20260707",
        userAgent: "Mozilla/5.0 (SMART-TV; Linux; Tizen 2.4.0) AppleWebKit/538.1 (KHTML, like Gecko) Version/2.4.0 TV Safari/538.1",
        device: [
            "deviceMake": "Samsung",
            "deviceModel": "UKS9800",
            "osName": "Tizen",
            "osVersion": "2.4.0",
            "userAgent": "Mozilla/5.0 (SMART-TV; Linux; Tizen 2.4.0) AppleWebKit/538.1 (KHTML, like Gecko) Version/2.4.0 TV Safari/538.1",
        ],
        origin: "https://www.youtube.com",
        platform: "TV",
        cacheKeyOverride: "TVHTML5_SAMSUNG"
    )

    /// www.youtube.com Safari web client (`yt-dlp` `web_safari`): supports account cookies and returns
    /// HLS manifests (`hlsManifestUrl`) that require no GVS PO token even for non-Premium accounts.
    static let webSafari = ClientProfile(
        name: "WEB", id: 1, version: "2.20260708.00.00",
        userAgent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
            + "(KHTML, like Gecko) Version/15.5 Safari/605.1.15,gzip(gfe)",
        device: [
            "userAgent": .string("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
                + "(KHTML, like Gecko) Version/15.5 Safari/605.1.15,gzip(gfe)"),
        ],
        origin: "https://www.youtube.com",
        cacheKeyOverride: "WEB_SAFARI"
    )

    /// Mobile web client (`yt-dlp` `mweb`, iPad Safari UA): supports account cookies and returns
    /// HLS manifests (`hlsManifestUrl`) requiring no GVS PO token.
    static let mweb = ClientProfile(
        name: "MWEB", id: 2, version: "2.20260708.05.00",
        userAgent: "Mozilla/5.0 (iPad; CPU OS 16_7_10 like Mac OS X) AppleWebKit/605.1.15 "
            + "(KHTML, like Gecko) Version/16.6 Mobile/15E148 Safari/604.1,gzip(gfe)",
        device: [
            "userAgent": .string("Mozilla/5.0 (iPad; CPU OS 16_7_10 like Mac OS X) AppleWebKit/605.1.15 "
                + "(KHTML, like Gecko) Version/16.6 Mobile/15E148 Safari/604.1,gzip(gfe)"),
        ],
        origin: "https://www.youtube.com",
        platform: "MOBILE"
    )

    /// Plain stream URLs with no cipher and no PO token (yt-dlp `visionos`). Refuses
    /// "Made for Kids" videos.
    static let visionOS = ClientProfile(
        name: "VISIONOS", id: 101, version: "1.02",
        userAgent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 "
            + "(KHTML, like Gecko) Version/26.0 Safari/605.1.15",
        device: ["deviceMake": "Apple", "deviceModel": "RealityDevice17,1",
                 "osName": "visionOS", "osVersion": "26.5.23O471"]
    )

    /// The YouTube Music Android app: its lyrics pages are timed line by line, music.youtube.com's
    /// aren't. yt-dlp dropped `android_music` in 2025; this is its last profile (2024.12.23),
    /// and ytmusicapi's `get_lyrics(timestamps=True)` still asks as this client.
    static let androidMusic = ClientProfile(
        name: "ANDROID_MUSIC", id: 21, version: "7.27.52",
        userAgent: "com.google.android.apps.youtube.music/7.27.52 (Linux; U; Android 11) gzip",
        device: ["androidSdkVersion": 30, "osName": "Android", "osVersion": "11"]
    )

    /// Plays the "Made for Kids" songs visionOS refuses, also without cipher or PO token
    /// (yt-dlp `ios_producer`).
    static let iosProducer = ClientProfile(
        name: "IOS_PRODUCER", id: 92, version: "0.147.945",
        userAgent: "com.google.ios.youtubeproducer/0.147.945 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
        device: ["deviceMake": "Apple", "deviceModel": "iPhone16,2",
                 "osName": "iPhone", "osVersion": "18.3.2.22D82"]
    )
}

// MARK: - Sign-in plug point

/// What a signed-in session adds to requests; `YouTubeSession` is the one there is. Pass it to
/// `YTMClient.setAuth(_:)`.
public protocol InnerTubeAuth: Sendable {
    /// Headers for a request to `origin` (e.g. `https://music.youtube.com`): `Cookie` (it
    /// replaces the anonymous consent cookie), `Authorization: SAPISIDHASH …`,
    /// `X-Goog-AuthUser`, and `X-Goog-PageId` for a brand channel.
    func headers(origin: String) async throws -> [String: String]
    /// Every response to a signed request, so its `Set-Cookie` lines can be merged back into
    /// the session (`HTTPCookie.cookies(withResponseHeaderFields:for:)`). Google treats a
    /// session that never takes the rotated cookies as stolen.
    func received(_ response: HTTPURLResponse) async
}

// MARK: - Errors

public enum YTMError: Error, Sendable, Hashable, LocalizedError {
    /// A non-2xx answer, with InnerTube's own `error.message` when it gave one.
    case http(status: Int, message: String)
    /// The answer wasn't what the parser needs.
    case badResponse(String)
    /// YouTube wants a signed-in user: a bot check ("Sign in to confirm you're not a bot") or
    /// a private video.
    case loginRequired(String)
    case ageRestricted(String)
    case premiumOnly(String)
    /// Removed, blocked where you are, or otherwise refused (`ERROR`, `UNPLAYABLE`).
    case unplayable(String)
    /// YouTube Music has no page for it: a playlist deleted there, an album or artist taken down.
    case gone(String)
    /// The player answered but listed nothing Neiro can play.
    case noAudioStream
    /// Not signed in, or Google no longer takes the session (revoked, password changed, or
    /// answered as no one: `logged_in=0`). Sign in again.
    case signedOut

    public var errorDescription: String? {
        switch self {
        case .http(let status, let message):
            message.isEmpty
                ? String(localized: "YouTube Music answered HTTP \(status).", bundle: .main)
                : String(localized: "YouTube Music answered HTTP \(status): \(message)", bundle: .main)
        case .badResponse(let what):
            String(localized: "YouTube Music sent an answer Neiro can't read (\(what)).", bundle: .main)
        case .loginRequired(let reason):
            String(localized: "YouTube wants you to sign in to play this: \(reason)", bundle: .main)
        case .ageRestricted:
            String(localized: "This song is age-restricted. Age-restricted songs need a signed-in Premium account, and Neiro doesn't support that yet.", bundle: .main)
        case .premiumOnly:
            String(localized: "This song is for YouTube Music Premium members only.", bundle: .main)
        case .unplayable(let reason):
            String(localized: "This song can't be played: \(reason)", bundle: .main)
        case .noAudioStream:
            String(localized: "YouTube didn't offer a playable audio stream for this song.", bundle: .main)
        case .gone:
            String(localized: "YouTube Music doesn't have this any more.", bundle: .main)
        case .signedOut:
            String(localized: "You're signed out of YouTube. Sign in again.", bundle: .main)
        }
    }
}

// MARK: - Transport

/// `INNERTUBE_CLIENT_VERSION` and `VISITOR_DATA` from music.youtube.com's `ytcfg`.
struct WebConfig: Sendable {
    var version: String
    var visitorData: String
    var fetchedAt: Date
}

extension YTMClient {
    /// How long a scraped client version and visitor ID are trusted.
    static let webConfigTTL: TimeInterval = 24 * 3600
    /// After a failed scrape, how long to make do with the fallback before trying again.
    static let webConfigRetry: TimeInterval = 60

    /// POST `body` to `/youtubei/v1/{endpoint}` as a web client (music.youtube.com's by
    /// default), signed when there's a session. A signed request answered as no one throws
    /// `YTMError.signedOut`.
    func call(_ endpoint: String, _ body: [String: JSON], as client: ClientProfile = .webRemix,
              hlOverride: String? = nil) async throws -> JSON {
        var reqContext = context
        if let hlOverride { reqContext.hl = hlOverride }
        var request = Self.innerTubeRequest(endpoint, body, client: client, web: await webConfig(), context: reqContext)
        let auth = self.auth
        if let auth {
            for (name, value) in try await auth.headers(origin: client.origin) {
                request.setValue(value, forHTTPHeaderField: name)
            }
        }
        let response = try await send(request, signedBy: auth)
        if auth != nil, Self.isLoggedOut(response) { throw YTMError.signedOut }
        return response
    }

    /// The request `call` sends, before any sign-in headers: built apart so tests can read it.
    static func innerTubeRequest(_ endpoint: String, _ body: [String: JSON], client profile: ClientProfile = .webRemix,
                                 web: WebConfig, context: RequestContext) -> URLRequest {
        // The scraped version is music.youtube.com's; other clients use their own.
        let version = profile.name == ClientProfile.webRemix.name ? web.version : profile.version
        var client = profile.device.merging([
            "clientName": .string(profile.name),
            "clientVersion": .string(version),
            "hl": .string(context.hl),
            "gl": .string(context.gl),
            "timeZone": .string(context.timeZone.identifier),
            "utcOffsetMinutes": .number(Double(context.timeZone.secondsFromGMT() / 60)),
            "platform": .string(profile.platform),
        ]) { _, new in new }
        if !web.visitorData.isEmpty { client["visitorData"] = .string(web.visitorData) }
        var payload = body
        payload["context"] = context.restricted
            ? ["client": .object(client), "user": ["enableSafetyMode": true]]
            : ["client": .object(client)]

        let origin = profile.origin
        var request = jsonRequest(URL(string: "\(origin)/youtubei/v1/\(endpoint)?prettyPrint=false")!, payload)
        request.setValue(profile.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(String(profile.id), forHTTPHeaderField: "X-YouTube-Client-Name")
        request.setValue(version, forHTTPHeaderField: "X-YouTube-Client-Version")
        if !web.visitorData.isEmpty { request.setValue(web.visitorData, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.setValue(origin, forHTTPHeaderField: "X-Origin")
        request.setValue(origin + "/", forHTTPHeaderField: "Referer")
        request.setValue(ClientProfile.consentCookie, forHTTPHeaderField: "Cookie")
        return request
    }

    /// A JSON POST that leaves cookie handling to us: URLSession's shared cookie store must
    /// never add YouTube's tracking cookies to anonymous requests (or mix them into a session).
    static func jsonRequest(_ url: URL, _ body: [String: JSON]) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSON.object(body).data()
        return request
    }

    /// Send, hand a signed request's response to its session (for `Set-Cookie`, errors
    /// included), and turn a non-2xx answer into `YTMError.http` with InnerTube's message.
    func send(_ request: URLRequest, signedBy auth: (any InnerTubeAuth)? = nil) async throws -> JSON {
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.dataWithTLSRetry(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()   // a cancelled task's request: so callers can tell it from a failure
        }
        guard let http = response as? HTTPURLResponse else { throw YTMError.badResponse("not HTTP") }
        if let auth {
            await auth.received(http)
            if http.statusCode == 401 { throw YTMError.signedOut }
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = (try? JSON(data: data))?["error"]["message"].string ?? ""
            throw YTMError.http(status: http.statusCode, message: message)
        }
        do { return try JSON(data: data) } catch { throw YTMError.badResponse("not JSON") }
    }

    /// Signed-in answers say whether they were answered as someone: `logged_in` `"0"` in
    /// `responseContext.serviceTrackingParams` means Google no longer takes the session.
    static func isLoggedOut(_ response: JSON) -> Bool {
        response["responseContext"]["serviceTrackingParams"].array.contains { service in
            service["params"].array.contains { $0["key"] == "logged_in" && $0["value"] == "0" }
        }
    }

    /// The cached client version and visitor ID, read again when a day old. Concurrent
    /// callers share one fetch. Signed in, the page is read with the session's cookies, so
    /// requests carry the account's own visitor ID, as the site's do.
    func webConfig() async -> WebConfig {
        if let web, Date().timeIntervalSince(web.fetchedAt) < Self.webConfigTTL { return web }
        if let webTask { return await webTask.value }
        let auth = self.auth
        let task = Task { [session] in
            let cookie = try? await auth?.headers(origin: ClientProfile.musicOrigin)["Cookie"]
            let (web, response) = await Self.scrapeWebConfig(session, cookie: cookie)
            if let auth, let response { await auth.received(response) }
            return web
        }
        webTask = task
        let fresh = await task.value
        // Unless `setAuth` dropped this fetch meanwhile.
        if webTask == task {
            web = fresh
            webTask = nil
        }
        return fresh
    }

    /// A visitor ID of no account's, for the app clients' `/player`: signed in, `webConfig`'s is the
    /// account's own, and would tie those anonymous requests to it.
    /// ponytail: concurrent first callers each read the page; share one fetch if that ever matters.
    func anonymousVisitorData() async -> String {
        guard auth != nil else { return await webConfig().visitorData }
        if let anonymousWeb, Date().timeIntervalSince(anonymousWeb.fetchedAt) < Self.webConfigTTL {
            return anonymousWeb.visitorData
        }
        let fresh = await Self.scrapeWebConfig(session).0
        anonymousWeb = fresh
        return fresh.visitorData
    }

    /// Read `ytcfg` from music.youtube.com's HTML. On failure: the hard-coded version and no
    /// visitor ID, dated so it's tried again after `webConfigRetry`.
    static func scrapeWebConfig(_ session: URLSession, cookie: String? = nil) async -> (WebConfig, HTTPURLResponse?) {
        var request = URLRequest(url: URL(string: ClientProfile.musicOrigin)!, timeoutInterval: 20)
        request.httpShouldHandleCookies = false
        request.setValue(ClientProfile.safariUA, forHTTPHeaderField: "User-Agent")
        request.setValue(cookie ?? ClientProfile.consentCookie, forHTTPHeaderField: "Cookie")
        let answer = try? await session.dataWithTLSRetry(for: request)
        let http = answer?.1 as? HTTPURLResponse
        if let (data, _) = answer, http?.statusCode == 200,
           let web = parseWebConfig(String(bytes: data, encoding: .utf8) ?? "") {
            return (web, http)
        }
        let retryAt = Date().addingTimeInterval(webConfigRetry - webConfigTTL)
        return (WebConfig(version: ClientProfile.webRemix.version, visitorData: "", fetchedAt: retryAt), http)
    }

    static func parseWebConfig(_ html: String) -> WebConfig? {
        func value(_ key: String) -> String? {
            guard let start = html.range(of: "\"\(key)\":\"") else { return nil }
            let rest = html[start.upperBound...]
            return rest.firstIndex(of: "\"").map { String(rest[..<$0]) }.flatMap { $0.isEmpty ? nil : $0 }
        }
        guard let visitor = value("VISITOR_DATA") else { return nil }
        let version = value("INNERTUBE_CLIENT_VERSION") ?? value("INNERTUBE_CONTEXT_CLIENT_VERSION")
        return WebConfig(version: version ?? ClientProfile.webRemix.version, visitorData: visitor, fetchedAt: Date())
    }
}

extension URLSession {
    /// Performs `data(for:)`, retrying once on a fresh TCP-only ephemeral session when the TLS
    /// handshake fails (`NSURLErrorSecureConnectionFailed`, -1200) behind proxies after QUIC/H3 upgrades.
    func dataWithTLSRetry(for request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await data(for: request)
        } catch let error as URLError where error.code == .secureConnectionFailed {
            if self !== URLSession.shared {
                await reset()
            }
            let config = URLSessionConfiguration.ephemeral
            config.httpShouldSetCookies = false
            config.httpCookieAcceptPolicy = .never
            config.urlCache = nil
            config.protocolClasses = configuration.protocolClasses
            config.timeoutIntervalForRequest = configuration.timeoutIntervalForRequest
            let fresh = URLSession(configuration: config)
            defer { fresh.finishTasksAndInvalidate() }
            var retryRequest = request
            retryRequest.cachePolicy = .reloadIgnoringLocalCacheData
            retryRequest.assumesHTTP3Capable = false
            return try await fresh.data(for: retryRequest)
        }
    }
}

/// Locale, time zone and Restricted Mode, sent in every request's context.
struct RequestContext: Sendable {
    var hl: String
    var gl: String
    var timeZone: TimeZone
    /// Restricted Mode (`user.enableSafetyMode`, as youtube.com sends it): YouTube leaves explicit
    /// songs out of search, Home, radios and the rest of what it lists.
    var restricted = false

    /// ISO 3166-1 alpha-2 regions where YouTube Music is available. Passing an unsupported code
    /// such as `CN` or `RU` causes `WEB_REMIX` (`/youtubei/v1/browse`) to fail with HTTP 400
    /// ("Request contains an invalid argument.").
    static let supportedRegions: Set<String> = [
        "DZ", "AS", "AR", "AW", "AU", "AT", "AZ",
        "BH", "BD", "BY", "BE", "BM", "BO", "BA", "BR", "BG",
        "KH", "CA", "KY", "CL", "CO", "CR", "HR", "CY", "CZ",
        "DK", "DO",
        "EC", "EG", "SV", "EE",
        "FI", "FR", "GF", "PF",
        "GE", "DE", "GH", "GR", "GP", "GU", "GT",
        "HN", "HK", "HU",
        "IS", "IN", "ID", "IQ", "IE", "IL", "IT",
        "JM", "JP", "JO",
        "KZ", "KE", "KW",
        "LA", "LV", "LB", "LY", "LI", "LT", "LU",
        "MY", "MT", "MX", "MA",
        "NP", "NL", "NZ", "NI", "NG", "MK", "MP", "NO",
        "OM",
        "PK", "PA", "PG", "PY", "PE", "PH", "PL", "PT", "PR",
        "QA",
        "RE", "RO",
        "SA", "SN", "RS", "SG", "SK", "SI", "ZA", "KR", "ES", "LK", "SE", "CH",
        "TW", "TZ", "TH", "TN", "TR", "TC",
        "VI", "UG", "UA", "AE", "GB", "US", "UY",
        "VE", "VN",
        "YE",
        "ZW",
    ]

    /// Normalizes a country code (`gl`) for InnerTube, falling back to `"US"` when unsupported or malformed.
    static func normalizedRegion(_ raw: String?) -> String {
        let code = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return supportedRegions.contains(code) ? code : "US"
    }

    /// Normalizes a language tag (`hl`) for InnerTube. YouTube expects `zh-CN` / `zh-TW` / `zh-HK`
    /// rather than bare `zh` or script-only `zh-Hans`/`zh-Hant`.
    static func normalizedLanguage(_ raw: String?, script: String? = nil, region: String? = nil) -> String {
        let cleaned = (raw ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: "-")
        guard !cleaned.isEmpty else { return "en" }

        let parts = cleaned.split(separator: "-").map(String.init)
        let primary = parts[0].lowercased()
        let parsedScript = script ?? parts.dropFirst().first { $0.count == 4 }
        let parsedRegion = region ?? parts.dropFirst().first {
            $0.count == 2 || ($0.count == 3 && $0.allSatisfy(\.isNumber))
        }
        let upperRegion = parsedRegion?.uppercased()

        switch primary {
        case "zh":
            let lowerScript = parsedScript?.lowercased()
            if lowerScript == "hans" { return "zh-CN" }
            if lowerScript == "hant" {
                return (upperRegion == "HK" || upperRegion == "MO") ? "zh-HK" : "zh-TW"
            }
            switch upperRegion {
            case "HK", "MO": return "zh-HK"
            case "TW": return "zh-TW"
            default: return "zh-CN"
            }
        case "pt":
            return upperRegion == "PT" ? "pt-PT" : "pt"
        case "en":
            return upperRegion == "GB" ? "en-GB" : "en"
        case "fr":
            return upperRegion == "CA" ? "fr-CA" : "fr"
        case "es":
            return upperRegion == "419" ? "es-419" : "es"
        case "nb":
            return "no"
        case "tl":
            return "fil"
        default:
            if (primary.count == 2 || primary.count == 3), primary.allSatisfy(\.isLetter) {
                return primary
            }
            return "en"
        }
    }

    /// Resolves InnerTube `(hl, gl)` from a Foundation `Locale`.
    static func resolved(locale: Locale) -> (hl: String, gl: String) {
        let lang = locale.language.languageCode?.identifier
        let script = locale.language.script?.identifier
        let region = locale.region?.identifier ?? locale.language.region?.identifier
        return (
            hl: normalizedLanguage(lang, script: script, region: region),
            gl: normalizedRegion(region)
        )
    }
}
