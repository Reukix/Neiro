import CryptoKit
import Foundation

/// A signed-in Google session: the cookies the sign-in web view collected, kept fresh.
///
/// Google replaces some of a session's cookies as it's used (`__Secure-1PSIDTS`, `SIDCC`, …)
/// and treats a copy that never takes the new ones as stolen. So every signed response's
/// `Set-Cookie` is merged back, `RotateCookies` is called as an open tab does, and each change
/// goes to `onCookiesChanged` for the app to save.
public actor YouTubeSession: InnerTubeAuth {
    /// How often an open YouTube tab rotates its cookies.
    static let rotationInterval: TimeInterval = 10 * 60
    /// Google answers a second rotation within a minute with HTTP 429.
    static let rotationDebounce: TimeInterval = 60

    private var jar: [(name: String, value: String)]
    private let authUser: Int
    private let pageID: String?
    private let onCookiesChanged: @Sendable (String) -> Void
    private let session: URLSession
    private var rotatedAt: Date?
    private var rotation: Task<Void, Never>?

    /// Ephemeral cookie-free session for `RotateCookies` so system cookie storage never mixes
    /// across accounts or stale sessions.
    public static let defaultSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    /// - Parameters:
    ///   - cookies: the `Cookie` header the sign-in web view collected for music.youtube.com.
    ///   - authUser: which signed-in Google account (`X-Goog-AuthUser`), 0 for the first.
    ///   - pageID: a brand channel to act as (`X-Goog-PageId`); nil for the account's own.
    ///   - onCookiesChanged: the new full header, whenever `Set-Cookie` or rotation changes it.
    public init(cookies: String, authUser: Int = 0, pageID: String? = nil,
                session: URLSession = YouTubeSession.defaultSession,
                onCookiesChanged: @escaping @Sendable (String) -> Void) {
        self.jar = Self.parse(cookies)
        self.authUser = authUser
        self.pageID = pageID
        self.session = session
        self.onCookiesChanged = onCookiesChanged
    }

    deinit { rotation?.cancel() }

    /// The current `Cookie` header.
    public var cookieHeader: String {
        jar.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    // MARK: InnerTubeAuth

    public func headers(origin: String) throws -> [String: String] {
        var headers = [
            "Cookie": cookieHeader,
            "Authorization": try Self.authorization(cookies: jar, origin: origin, at: Date()),
            "X-Goog-AuthUser": String(authUser),
        ]
        if let pageID { headers["X-Goog-PageId"] = pageID }
        return headers
    }

    public func received(_ response: HTTPURLResponse) {
        guard let url = response.url else { return }
        var fields: [String: String] = [:]
        for case let (name as String, value as String) in response.allHeaderFields { fields[name] = value }
        merge(HTTPCookie.cookies(withResponseHeaderFields: fields, for: url))
    }

    // MARK: Rotation

    /// Ask Google for fresh session cookies (`accounts.youtube.com/RotateCookies`), as an open
    /// YouTube tab does. Throws `YTMError.signedOut` when Google no longer knows the session.
    public func rotateCookies() async throws {
        if let rotatedAt, Date().timeIntervalSince(rotatedAt) < Self.rotationDebounce { return }
        let origin = "https://accounts.youtube.com"
        var request = URLRequest(url: URL(string: "\(origin)/RotateCookies")!, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue(ClientProfile.safariUA, forHTTPHeaderField: "User-Agent")
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        // The body a YouTube tab sends.
        request.httpBody = Data(#"[000,"-0000000000000000000"]"#.utf8)
        let (_, response) = try await session.dataWithTLSRetry(for: request)
        guard let http = response as? HTTPURLResponse else { throw YTMError.badResponse("not HTTP") }
        if http.statusCode == 401 { throw YTMError.signedOut }
        guard (200..<300).contains(http.statusCode) else { throw YTMError.http(status: http.statusCode, message: "") }
        received(http)
        rotatedAt = Date()
    }

    /// Rotate now and then every ~10 minutes, for as long as this session is alive; stops if
    /// Google signs it out. Calling it again does nothing.
    public func startRotating() {
        guard rotation == nil else { return }
        // Held weakly, also across the sleep: dropping the session ends the loop (deinit cancels it).
        rotation = Task { [weak self] in
            while !Task.isCancelled, self != nil {
                do { try await self?.rotateCookies() } catch YTMError.signedOut { return } catch {}
                try? await Task.sleep(for: .seconds(YouTubeSession.rotationInterval))
            }
        }
    }

    // MARK: Cookies

    /// Take in cookies a response set. Only youtube.com-wide ones count, and deletions are
    /// left out: a revoked session shows in `logged_in=0` answers instead.
    func merge(_ cookies: [HTTPCookie]) {
        var changed = false
        for cookie in cookies {
            let wide = cookie.domain == ".youtube.com" || cookie.domain == "youtube.com"
            let deleted = cookie.value.isEmpty || cookie.expiresDate.map { $0 <= Date() } == true
            guard wide, !deleted else { continue }
            if let i = jar.firstIndex(where: { $0.name == cookie.name }) {
                guard jar[i].value != cookie.value else { continue }
                jar[i].value = cookie.value
            } else {
                jar.append((cookie.name, cookie.value))
            }
            changed = true
        }
        if changed { onCookiesChanged(cookieHeader) }
    }

    static func parse(_ header: String) -> [(name: String, value: String)] {
        header.split(separator: ";").compactMap { pair in
            let parts = pair.trimmingCharacters(in: .whitespaces).split(separator: "=", maxSplits: 1)
            guard parts.count == 2, !parts[0].isEmpty else { return nil }
            return (String(parts[0]), String(parts[1]))
        }
    }

    /// `SAPISIDHASH {ts}_{sha1("{ts} {SAPISID} {origin}")}`, and the `SAPISID1PHASH` and
    /// `SAPISID3PHASH` variants from `__Secure-1PAPISID` and `__Secure-3PAPISID`, as the web
    /// clients send it (falling back `SAPISIDHASH` to `__Secure-3PAPISID` if `SAPISID` is absent,
    /// matching yt-dlp). No APISID cookie: these aren't a signed-in session's cookies.
    static func authorization(cookies: [(name: String, value: String)], origin: String, at date: Date) throws
        -> String {
        let ts = Int(date.timeIntervalSince1970)
        let sapisid = cookies.first(where: { $0.name == "SAPISID" })?.value
            ?? cookies.first(where: { $0.name == "__Secure-3PAPISID" })?.value
        let oneP = cookies.first(where: { $0.name == "__Secure-1PAPISID" })?.value
        let threeP = cookies.first(where: { $0.name == "__Secure-3PAPISID" })?.value
        let schemes: [(String, String?)] = [
            ("SAPISIDHASH", sapisid),
            ("SAPISID1PHASH", oneP),
            ("SAPISID3PHASH", threeP),
        ]
        let parts = schemes.compactMap { scheme, sid -> String? in
            guard let sid else { return nil }
            let hash = Insecure.SHA1.hash(data: Data("\(ts) \(sid) \(origin)".utf8))
            return "\(scheme) \(ts)_" + hash.map { String(format: "%02x", $0) }.joined()
        }
        guard !parts.isEmpty else { throw YTMError.signedOut }
        return parts.joined(separator: " ")
    }
}

// MARK: - Account

/// A song's rating: each is its own InnerTube endpoint (`like/like`, …).
public enum Rating: String, Sendable {
    case like, dislike
    case indifferent = "removelike"
}

/// Who's signed in, as the account menu shows it (a brand channel's, when acting as one).
public struct AccountInfo: Sendable, Hashable {
    public let name: String
    public let handle: String?
    public let photo: URL?
    /// Whether the account has YouTube Premium; nil when that couldn't be checked.
    public let isPremium: Bool?
}

/// A brand channel the signed-in Google account manages. Requests go as it with `YouTubeSession(pageID:)`.
public struct BrandChannel: Sendable, Hashable, Codable {
    public let pageID: String
    public let name: String
    public let handle: String?
    public let photo: URL?

    public init(pageID: String, name: String, handle: String?, photo: URL?) {
        self.pageID = pageID
        self.name = name
        self.handle = handle
        self.photo = photo
    }
}

/// The signed-in Google account as YouTube Music's account switcher lists it: its ID and the brand channels it manages.
public struct AccountList: Sendable, Hashable {
    /// Google's (obfuscated) ID for the account: the same on every sign-in, so a second sign-in to it can be told
    /// from another account with the same name. Nil if the list didn't say.
    public let accountID: String?
    public let channels: [BrandChannel]
}

extension YTMClient {
    /// The signed-in Google account's ID and the brand channels it manages, from YouTube Music's account switcher.
    public func accountList() async throws -> AccountList {
        guard auth != nil else { throw YTMError.signedOut }
        return Self.accountList(try await call("account/accounts_list", [:]))
    }

    /// Each `accountItem` that names a page to act as (`pageIdToken`) is a brand channel; the one that doesn't is the
    /// account itself, with its ID in `accountStateToken`. A sign-in here holds one Google account, so every page
    /// listed is one of its channels.
    static func accountList(_ list: JSON) -> AccountList {
        var items: [JSON] = []
        func collect(_ value: JSON) {
            switch value {
            case .object(let object):
                for (key, child) in object { if key == "accountItem" { items.append(child) } else { collect(child) } }
            case .array(let array): array.forEach(collect)
            default: break
            }
        }
        collect(list)
        var accountID: String?
        var channels: [BrandChannel] = []
        for item in items {
            let tokens = item["serviceEndpoint"]["selectActiveIdentityEndpoint"]["supportedTokens"].array
            guard let pageID = tokens.lazy.compactMap({ $0["pageIdToken"]["pageId"].string }).first else {
                accountID = accountID ?? tokens.lazy.compactMap { $0["accountStateToken"]["obfuscatedGaiaId"].string }
                    .first
                continue
            }
            guard let name = Pages.text(item["accountName"]), !channels.contains(where: { $0.pageID == pageID })
            else { continue }
            let photo = item["accountPhoto"]["thumbnails"].array.last?["url"].string.flatMap(URL.init(string:))
            channels.append(BrandChannel(pageID: pageID, name: name, handle: Pages.text(item["channelHandle"]),
                                         photo: photo))
        }
        return AccountList(accountID: accountID, channels: channels)
    }

    /// The signed-in account. Also learns whether it has Premium, which picks the stream path.
    public func account() async throws -> AccountInfo {
        guard auth != nil else { throw YTMError.signedOut }
        async let premium = premiumStatus()
        let menu = try await call("account/account_menu", [:])
        guard let info = Self.accountInfo(menu, isPremium: await premium) else {
            throw YTMError.badResponse("no account header")
        }
        isPremium = info.isPremium
        return info
    }

    /// Liked Music (`VLLM`), every page of it.
    public func likedSongs() async throws -> [Track] {
        guard auth != nil else { throw YTMError.signedOut }
        var page = Pages.playlist(try await call("browse", ["browseId": "VLLM"]))
        var tracks = page.tracks
        // ponytail: whole list, up to 50 pages (~5,000 songs); page on demand if libraries get bigger.
        for _ in 1..<50 {
            guard let token = page.continuation else { break }
            page = Pages.playlist(try await call("browse", ["continuation": .string(token)]))
            tracks += page.tracks
        }
        return tracks
    }

    /// Likes, dislikes or clears the rating of a song on the signed-in account (Liked Music follows).
    public func rate(_ videoID: String, _ rating: Rating) async throws {
        guard auth != nil else { throw YTMError.signedOut }
        _ = try await call("like/\(rating.rawValue)", ["target": ["videoId": .string(videoID)]])
    }

    /// Subscribes the signed-in account to a channel (`ArtistPage.channelID`), or unsubscribes it.
    public func subscribe(_ channelID: String, _ subscribed: Bool) async throws {
        guard auth != nil else { throw YTMError.signedOut }
        _ = try await call(subscribed ? "subscription/subscribe" : "subscription/unsubscribe",
                           ["channelIds": [.string(channelID)]])
    }

    /// Premium, read from youtube.com's top bar logo as yt-dlp does; nil when the check fails.
    func premiumStatus() async -> Bool? {
        guard let browse = try? await call("browse", ["browseId": "FEwhat_to_watch"], as: .web) else { return nil }
        return Self.hasPremiumLogo(browse)
    }

    static func hasPremiumLogo(_ browse: JSON) -> Bool? {
        let logo = browse["topbar"]["desktopTopbarRenderer"]["logo"]["topbarLogoRenderer"]
        guard let icon = logo["iconImage"]["iconType"].string else { return nil }
        let tooltip = Pages.text(logo["tooltipText"])?.lowercased() ?? ""
        return icon == "YOUTUBE_PREMIUM_LOGO" || tooltip.contains("premium")
    }

    /// `account/account_menu`: the header sits deep in a popup, so it's found by name.
    static func accountInfo(_ menu: JSON, isPremium: Bool?) -> AccountInfo? {
        guard let header = menu.first("activeAccountHeaderRenderer"), let name = Pages.text(header["accountName"])
        else { return nil }
        let photo = header["accountPhoto"]["thumbnails"].array.last?["url"].string.flatMap(URL.init(string:))
        return AccountInfo(name: name, handle: Pages.text(header["channelHandle"]), photo: photo, isPremium: isPremium)
    }
}

extension JSON {
    /// The first value under `key`, anywhere below (depth first).
    func first(_ key: String) -> JSON? {
        switch self {
        case .object(let o): o[key] ?? o.values.lazy.compactMap { $0.first(key) }.first
        case .array(let a): a.lazy.compactMap { $0.first(key) }.first
        default: nil
        }
    }
}
