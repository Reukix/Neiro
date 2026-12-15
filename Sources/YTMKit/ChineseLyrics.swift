import Foundation

/// NetEase Cloud Music and QQ Music lyrics providers, with smart candidate matching and bilingual
/// LRC translation merging. No API key or account is needed.
extension YTMClient {
    private static let neteaseCookie = "appver=2.9.7; os=pc"

    /// Searches NetEase Cloud Music for the best matching track and fetches its timed + translated lyrics.
    func neteaseLyrics(title: String, artist: String, duration: TimeInterval?) async throws -> Lyrics? {
        let queries = LyricsMatch.searchQueries(title: title, artist: artist)
        guard !queries.isEmpty else { return nil }

        var triedIDs: Set<String> = []
        var firstPlain: Lyrics?
        for query in queries {
            let candidates = await neteaseSearchCandidates(query: query)
            let ranked = LyricsMatch.rank(candidates, title: title, artist: artist, duration: duration)
            for candidate in ranked.prefix(4) where triedIDs.insert(candidate.id).inserted {
                guard let lyrics = await fetchNetEaseLyric(id: candidate.id) else { continue }
                if lyrics.isSynced { return lyrics }
                if firstPlain == nil { firstPlain = lyrics }
            }
        }
        return firstPlain
    }

    private func neteaseSearchCandidates(query: String) async -> [LyricsCandidate] {
        // Primary: desktop cloudsearch returns rich aliases (`alia`, `tns`, `ar[].alias`) and avoids `/web` 405/406 blocks.
        if let url = URL(string: "https://music.163.com/api/cloudsearch/pc") {
            var request = URLRequest(url: url, timeoutInterval: 12)
            request.httpMethod = "POST"
            request.httpShouldHandleCookies = false
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
            request.setValue("https://music.163.com", forHTTPHeaderField: "Origin")
            request.setValue(Self.neteaseCookie, forHTTPHeaderField: "Cookie")
            request.setValue(ClientProfile.safariUA, forHTTPHeaderField: "User-Agent")
            var form = URLComponents()
            form.queryItems = [
                URLQueryItem(name: "s", value: query),
                URLQueryItem(name: "type", value: "1"),
                URLQueryItem(name: "limit", value: "10"),
                URLQueryItem(name: "offset", value: "0"),
            ]
            request.httpBody = form.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
            if let json = try? await send(request) {
                let candidates = Pages.neteaseCandidates(json)
                if !candidates.isEmpty { return candidates }
            }
        }

        // Fallback: legacy web search endpoint.
        var components = URLComponents(string: "https://music.163.com/api/search/get/web")!
        components.queryItems = [
            URLQueryItem(name: "s", value: query),
            URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "limit", value: "10"),
        ]
        var fallback = URLRequest(url: components.url!, timeoutInterval: 12)
        fallback.httpShouldHandleCookies = false
        fallback.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        fallback.setValue(Self.neteaseCookie, forHTTPHeaderField: "Cookie")
        fallback.setValue(ClientProfile.safariUA, forHTTPHeaderField: "User-Agent")
        guard let json = try? await send(fallback) else { return [] }
        return Pages.neteaseCandidates(json)
    }

    private func fetchNetEaseLyric(id: String) async -> Lyrics? {
        var lyricURL = URLComponents(string: "https://music.163.com/api/song/lyric")!
        lyricURL.queryItems = [
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "lv", value: "1"),
            URLQueryItem(name: "tv", value: "1"),
        ]
        var lyricRequest = URLRequest(url: lyricURL.url!, timeoutInterval: 12)
        lyricRequest.httpShouldHandleCookies = false
        lyricRequest.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        lyricRequest.setValue(Self.neteaseCookie, forHTTPHeaderField: "Cookie")
        lyricRequest.setValue(ClientProfile.safariUA, forHTTPHeaderField: "User-Agent")
        guard let response = try? await send(lyricRequest) else { return nil }
        return Pages.neteaseLyrics(response)
    }

    /// Searches QQ Music for the best matching track and fetches its timed + translated lyrics.
    func qqMusicLyrics(title: String, artist: String, duration: TimeInterval?) async throws -> Lyrics? {
        let queries = LyricsMatch.searchQueries(title: title, artist: artist)
        guard !queries.isEmpty else { return nil }

        var triedIDs: Set<String> = []
        var firstPlain: Lyrics?
        for query in queries {
            let candidates = await qqMusicSearchCandidates(query: query)
            let ranked = LyricsMatch.rank(candidates, title: title, artist: artist, duration: duration)
            for candidate in ranked.prefix(4) where triedIDs.insert(candidate.id).inserted {
                guard let lyrics = await fetchQQMusicLyric(songMID: candidate.id) else { continue }
                if lyrics.isSynced { return lyrics }
                if firstPlain == nil { firstPlain = lyrics }
            }
        }
        return firstPlain
    }

    private func qqMusicSearchCandidates(query: String) async -> [LyricsCandidate] {
        // Primary: QQ Music desktop RPC (integer `ct`/`cv` and `Origin` avoid login gate `code: 2001`).
        let body: [String: JSON] = [
            "comm": ["ct": 19, "cv": 1859, "uin": "0"],
            "req": [
                "method": "DoSearchForQQMusicDesktop",
                "module": "music.search.SearchCgiService",
                "param": [
                    "grp": 1,
                    "num_per_page": 10,
                    "page_num": 1,
                    "query": .string(query),
                    "search_type": 0,
                ],
            ],
        ]
        var searchRequest = Self.jsonRequest(URL(string: "https://u.y.qq.com/cgi-bin/musicu.fcg")!, body)
        searchRequest.timeoutInterval = 12
        searchRequest.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        searchRequest.setValue("https://y.qq.com", forHTTPHeaderField: "Origin")
        searchRequest.setValue(ClientProfile.safariUA, forHTTPHeaderField: "User-Agent")
        if let json = try? await send(searchRequest) {
            let candidates = Pages.qqMusicCandidates(json)
            if !candidates.isEmpty { return candidates }
        }

        // Fallback: classic QQ Music search endpoint.
        var fallbackURL = URLComponents(string: "https://c.y.qq.com/soso/fcgi-bin/client_search_cp")!
        fallbackURL.queryItems = [
            URLQueryItem(name: "w", value: query),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "p", value: "1"),
            URLQueryItem(name: "n", value: "10"),
            URLQueryItem(name: "cr", value: "1"),
            URLQueryItem(name: "new_json", value: "1"),
        ]
        var fallback = URLRequest(url: fallbackURL.url!, timeoutInterval: 12)
        fallback.httpShouldHandleCookies = false
        fallback.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        fallback.setValue(ClientProfile.safariUA, forHTTPHeaderField: "User-Agent")
        guard let json = try? await send(fallback) else { return [] }
        return Pages.qqMusicCandidates(json)
    }

    private func fetchQQMusicLyric(songMID: String) async -> Lyrics? {
        // Primary: `GetPlayLyricInfo` returns both timed LRC and Chinese translations (base64).
        let body: [String: JSON] = [
            "comm": ["ct": 19, "cv": 1859, "uin": "0"],
            "req": [
                "method": "GetPlayLyricInfo",
                "module": "music.musichallSong.PlayLyricInfo",
                "param": [
                    "songMID": .string(songMID),
                    "trans": 1,
                    "roma": 0,
                    "crypt": 0,
                    "lrc_t": 0,
                    "qrc": 0,
                ],
            ],
        ]
        var rpcRequest = Self.jsonRequest(URL(string: "https://u.y.qq.com/cgi-bin/musicu.fcg")!, body)
        rpcRequest.timeoutInterval = 12
        rpcRequest.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        rpcRequest.setValue("https://y.qq.com", forHTTPHeaderField: "Origin")
        rpcRequest.setValue(ClientProfile.safariUA, forHTTPHeaderField: "User-Agent")
        if let response = try? await send(rpcRequest), let lyrics = Pages.qqMusicLyrics(response), lyrics.isSynced {
            return lyrics
        }

        // Fallback: legacy `fcg_query_lyric_new.fcg`.
        var lyricURL = URLComponents(string: "https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg")!
        lyricURL.queryItems = [
            URLQueryItem(name: "songmid", value: songMID),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "nobase64", value: "1"),
        ]
        var lyricRequest = URLRequest(url: lyricURL.url!, timeoutInterval: 12)
        lyricRequest.httpShouldHandleCookies = false
        lyricRequest.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        lyricRequest.setValue(ClientProfile.safariUA, forHTTPHeaderField: "User-Agent")
        guard let response = try? await send(lyricRequest) else { return nil }
        return Pages.qqMusicLyrics(response)
    }
}

/// A search hit from an external lyrics provider, ranked against the YouTube Music track.
struct LyricsCandidate: Sendable, Equatable {
    let id: String
    let title: String
    let titleAliases: [String]
    let artists: [String]
    let duration: TimeInterval?

    init(
        id: String,
        title: String,
        titleAliases: [String] = [],
        artists: [String],
        duration: TimeInterval?
    ) {
        self.id = id
        self.title = title
        self.titleAliases = titleAliases
        self.artists = artists
        self.duration = duration
    }
}

/// Matching helpers to pick the right recording and avoid covers, live sets or instrumentals.
enum LyricsMatch {
    private static let variantKeywords = [
        "live", "remix", "cover", "instrumental", "karaoke", "dj", "acoustic", "sped up", "slowed",
        "acapella", "a capella", "mashup", "bootleg", "nightcore", "lofi", "lo-fi", "beat",
        "off vocal", "tv size",
        "翻唱", "伴奏", "纯音乐", "现场", "钢琴版", "吉他版", "混音", "弹唱", "清唱",
        "韩文版", "日文版", "英文版", "粤语版", "闽南语", "女声版", "男声版", "降调", "升调", "变速", "原唱",
    ]

    private static let genericLatinArtistWords: Set<String> = [
        "the", "dj", "mc", "mr", "ms", "mrs", "dr", "lil", "big", "feat", "ft", "vs", "and",
    ]

    /// Ordered queries to search Chinese lyrics providers: cleaned title + artist first, then title alone
    /// when artist romanization/stage-name mismatches might hide the studio track.
    static func searchQueries(title: String, artist: String) -> [String] {
        let primaryTitle = queryFriendly(preferredSearchTitle(title))
        guard !primaryTitle.isEmpty else { return [] }
        let cleanedArtist = cleanArtist(artist)
        let primaryArtist = queryFriendly(
            cleanedArtist.split(whereSeparator: { $0 == "," || $0 == "&" || $0 == "、" })
                .first.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        )
        let combined = [primaryTitle, primaryArtist].filter { !$0.isEmpty }.joined(separator: " ")
        if !primaryArtist.isEmpty && combined != primaryTitle {
            return [combined, primaryTitle]
        }
        return [primaryTitle]
    }

    /// Strips noisy YouTube suffixes like "(Official Video)" or "[MV]" before searching.
    static func searchQuery(title: String, artist: String) -> String {
        searchQueries(title: title, artist: artist).first ?? ""
    }

    static func cleanTitle(_ title: String) -> String {
        let stripped = title
            .replacing(
                /\s*[\(\[【（](?:(?:[^)\]】）]*[^)\]】）a-z])?(?:official|mv|video|audio|lyrics?|ver\.?|version|hd|4k|hq|ost|remaster(?:ed)?|theme\s+song|soundtrack|feat\.?|ft\.?)(?:[^)\]】）a-z][^)\]】）]*)?|[^)\]】）]*(?:电影|電影|电视剧|電視劇|影视剧|影視劇|影视|影視|动画|動畫|动漫|動漫|番剧|番劇|网剧|網劇|游戏|遊戲|纪录片|紀錄片|综艺|綜藝|原声|原聲|主题曲|主題曲|片尾曲|片头曲|片頭曲|插曲|推广曲|推廣曲|守护曲|守護曲|宣传曲|宣傳曲|人物曲|角色曲|角色歌|概念曲|印象曲|情感曲|先导曲|先導曲|先行曲|应援曲|應援曲|同人曲|剧情版|劇情版|完整版|正式版|专辑版|專輯版|《[^《》]+》)[^)\]】）]*)[\)\]】）]/
                    .ignoresCase(),
                with: ""
            )
            .replacing(/\s+(?:feat\.?|ft\.?)\s+.*$/.ignoresCase(), with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return stripped.isEmpty ? title.trimmingCharacters(in: .whitespacesAndNewlines) : stripped
    }

    private static func cleanArtist(_ artist: String) -> String {
        artist
            .replacing(/\s+-\s+Topic$/.ignoresCase(), with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Splits bilingual YouTube Music titles (`"怎麼了 - What's Wrong"`, `"如果可以 (...) - Red Scarf (...)"`)
    /// into clean candidate title strings, preferring the CJK side when present.
    static func titleVariants(_ title: String) -> [String] {
        let cleaned = cleanTitle(title)
        var parts: [String] = []
        let segments = title.split(separator: /\s+[-–—]\s+/).map { cleanTitle(String($0)) }.filter { !$0.isEmpty }
        if segments.count >= 2 {
            // Put CJK segment(s) first so search queries hit NetEase/QQ's primary Chinese/Japanese index.
            let cjk = segments.filter(containsCJK)
            let other = segments.filter { !containsCJK($0) }
            parts.append(contentsOf: cjk)
            parts.append(contentsOf: other)
        }
        if !cleaned.isEmpty { parts.append(cleaned) }

        var unique: [String] = []
        var seen: Set<String> = []
        for part in parts {
            let key = normalize(part)
            if !key.isEmpty && seen.insert(key).inserted {
                unique.append(part)
            }
        }
        return unique
    }

    private static func preferredSearchTitle(_ title: String) -> String {
        titleVariants(title).first ?? cleanTitle(title)
    }

    static func rank(_ candidates: [LyricsCandidate], title: String, artist: String,
                     duration: TimeInterval?) -> [LyricsCandidate] {
        let scored = candidates.compactMap { candidate -> (LyricsCandidate, Int)? in
            let s = score(candidate, title: title, artist: artist, duration: duration)
            return s >= 15 ? (candidate, s) : nil
        }
        return scored.sorted { $0.1 > $1.1 }.map(\.0)
    }

    static func score(_ candidate: LyricsCandidate, title: String, artist: String, duration: TimeInterval?) -> Int {
        let targetRawTitles = titleVariants(title)
        let targetTitles = targetRawTitles.map(normalize).filter { !$0.isEmpty }
        let candRawPrimary = cleanTitle(candidate.title)
        let candPrimary = normalize(candRawPrimary)
        let candRawAliases = candidate.titleAliases.flatMap(titleVariants)
        guard !targetTitles.isEmpty, !candPrimary.isEmpty else { return -100 }

        let titleMatch = matchTitle(
            targetRaw: targetRawTitles,
            candRawPrimary: candRawPrimary,
            candRawAliases: candRawAliases
        )
        guard case .none = titleMatch else {
            return scoreMatchedTitle(titleMatch, candidate: candidate, title: title, artist: artist, duration: duration)
        }
        return -100
    }

    private static func scoreMatchedTitle(
        _ titleMatch: TitleMatch,
        candidate: LyricsCandidate,
        title: String,
        artist: String,
        duration: TimeInterval?
    ) -> Int {
        let rawTarget = toSimplified(title).lowercased()
        let rawCand = toSimplified(candidate.title).lowercased()
        let hasVariantMismatch = variantKeywords.contains { rawCand.contains($0) && !rawTarget.contains($0) }

        let durationDiff: TimeInterval? = if let expected = duration, expected > 0,
                                             let actual = candidate.duration, actual > 0 {
            abs(actual - expected)
        } else {
            nil
        }

        let artistMatch = matchArtist(target: artist, candidates: candidate.artists)
        var total = titleMatch.points

        switch artistMatch {
        case .exact:
            total += 35
        case .partial:
            total += 20
        case .unknown:
            if !titleMatch.isExact { return -100 }
        case .different:
            return -100
        case .crossScript(let targetScripts, let candScripts):
            guard titleMatch.isExact,
                  !hasVariantMismatch,
                  allowCrossScriptMatch(
                      matchedTitle: titleMatch.matched,
                      targetScripts: targetScripts,
                      candidateScripts: candScripts,
                      durationDiff: durationDiff
                  ) else {
                return -100
            }
            total -= 15
        }

        if let expected = duration, expected > 0, let actual = candidate.duration, actual > 0 {
            let diff = abs(actual - expected)
            if actual < 60 && expected >= 120 {
                total -= 90
            } else if diff <= 2.5 {
                total += 35
            } else if diff <= 6 {
                total += 20
            } else if diff <= 12 {
                total += 5
            } else if diff > 45 {
                total -= 60
            } else if diff > 25 {
                total -= 40
            }
        }

        if hasVariantMismatch {
            total -= 40
        }
        return total
    }

    private enum TitleMatch {
        case exactPrimary(String)
        case exactAlias(String)
        case partialPrimary(String)
        case partialAlias(String)
        case none

        var isExact: Bool {
            switch self {
            case .exactPrimary, .exactAlias: true
            case .partialPrimary, .partialAlias, .none: false
            }
        }

        var matched: String {
            switch self {
            case .exactPrimary(let text), .exactAlias(let text),
                 .partialPrimary(let text), .partialAlias(let text):
                text
            case .none:
                ""
            }
        }

        var points: Int {
            switch self {
            case .exactPrimary: 55
            case .exactAlias: 50
            case .partialPrimary: 30
            case .partialAlias: 25
            case .none: -100
            }
        }
    }

    private enum ArtistScript: Hashable {
        case han
        case kana
        case hangul
        case latin
    }

    private enum ArtistMatch {
        case exact
        case partial
        case unknown
        case crossScript(targetScripts: Set<ArtistScript>, candidateScripts: Set<ArtistScript>)
        case different
    }

    private struct ArtistProfile {
        let tokens: Set<String>
        let cjkTokens: Set<String>
        let latinWordGroups: [(words: [String], fromMixed: Bool)]
        let romanizedForms: Set<String>
        let scripts: Set<ArtistScript>

        var isEmpty: Bool { tokens.isEmpty }
    }

    private static func matchTitle(
        targetRaw: [String],
        candRawPrimary: String,
        candRawAliases: [String]
    ) -> TitleMatch {
        let targets = targetRaw.compactMap { raw -> (raw: String, norm: String)? in
            let norm = normalize(raw)
            return norm.isEmpty ? nil : (raw, norm)
        }
        let candPrimaryNorm = normalize(candRawPrimary)
        guard !targets.isEmpty, !candPrimaryNorm.isEmpty else { return .none }

        if targets.contains(where: { $0.norm == candPrimaryNorm }) {
            return .exactPrimary(candPrimaryNorm)
        }

        let aliases = candRawAliases.compactMap { raw -> (raw: String, norm: String)? in
            let norm = normalize(raw)
            return norm.isEmpty ? nil : (raw, norm)
        }
        if let exactAlias = aliases.first(where: { alias in targets.contains { $0.norm == alias.norm } }) {
            return .exactAlias(exactAlias.norm)
        }

        if let target = targets.first(where: { isStrictPartialTitleMatch($0.raw, candRawPrimary) }) {
            return .partialPrimary(target.norm.count <= candPrimaryNorm.count ? target.norm : candPrimaryNorm)
        }

        for alias in aliases {
            if let target = targets.first(where: { isStrictPartialTitleMatch($0.raw, alias.raw) }) {
                return .partialAlias(target.norm.count <= alias.norm.count ? target.norm : alias.norm)
            }
        }
        return .none
    }

    /// Accepts partial title matches only for genuine subtitles/bilingual suffixes (e.g. `"天空之外"` vs
    /// `"天空之外 (季风吹向大海)"`), rejecting short substring collisions like `"Say"` in `"Everything Will Say Goodbye"`
    /// or mid-word hits like `"Say"` in `"Sayonara"`.
    private static func isStrictPartialTitleMatch(_ a: String, _ b: String) -> Bool {
        let na = normalize(a)
        let nb = normalize(b)
        guard !na.isEmpty, !nb.isEmpty, na != nb else { return false }

        let (shortRaw, shortNorm, longRaw, longNorm) = na.count <= nb.count ? (a, na, b, nb) : (b, nb, a, na)
        guard longNorm.contains(shortNorm) else { return false }

        // Require word-boundary alignment for non-CJK titles so `"Say"` never matches `"Sayonara"`.
        if !containsCJK(shortNorm) {
            let shortWords = wordTokens(shortRaw)
            let longWords = wordTokens(longRaw)
            guard !shortWords.isEmpty, containsContiguousSubsequence(longWords, shortWords) else { return false }
        }

        // Trailing parenthetical/bracket subtitle: `"天空之外"` vs `"天空之外 (季风吹向大海)"`.
        let strippedLong = normalize(stripTrailingParentheticals(longRaw))
        if !strippedLong.isEmpty, strippedLong == shortNorm {
            return true
        }

        // Bilingual concatenation without ` - `: `"夜に駆ける"` vs `"夜に駆ける Racing into the Night"`.
        if containsCJK(shortNorm), shortNorm.count >= 2 {
            let longCJK = String(longNorm.unicodeScalars.filter { isCJKScalar($0) })
            if longCJK == shortNorm {
                return true
            }
        }

        let ratio = Double(shortNorm.count) / Double(longNorm.count)
        let minLength = containsCJK(shortNorm) ? 2 : 4
        return shortNorm.count >= minLength && ratio >= 0.5
    }

    private static func stripTrailingParentheticals(_ text: String) -> String {
        text
            .replacing(/\s*(?:[\(\[【（][^)\]】）]*[\)\]】）]\s*)+$/, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func matchArtist(target: String, candidates: [String]) -> ArtistMatch {
        let targetProfile = artistProfile([target])
        let candProfile = artistProfile(candidates)
        guard !targetProfile.isEmpty, !candProfile.isEmpty else { return .unknown }

        if !targetProfile.tokens.isDisjoint(with: candProfile.tokens) {
            return .exact
        }
        if !targetProfile.romanizedForms.isDisjoint(with: candProfile.romanizedForms) {
            return .exact
        }

        // CJK containment (e.g. `"周深"` in `"卡布叻周深"`, `"宇多田"` from `"宇多田ヒカル"` in `"宇多田光"`).
        for t in targetProfile.cjkTokens where t.count >= 2 {
            if candProfile.cjkTokens.contains(where: { $0.contains(t) || (t.contains($0) && $0.count >= 2) }) {
                return .partial
            }
        }

        // Latin word-subset match (e.g. `"Eric"` from `"Eric周兴哲"` in `"Eric Chou"`), while rejecting
        // different people sharing a first name (`"John Mayer"` vs `"John Legend"`).
        for tGroup in targetProfile.latinWordGroups {
            for cGroup in candProfile.latinWordGroups where isLatinArtistSubset(tGroup, cGroup) {
                return .partial
            }
        }

        if targetProfile.scripts.isDisjoint(with: candProfile.scripts) {
            return .crossScript(targetScripts: targetProfile.scripts, candidateScripts: candProfile.scripts)
        }
        return .different
    }

    /// Cross-script artist mismatch is allowed only when an exact, distinctive title and matching duration
    /// strongly indicate a romanized/translated artist name (`Jay Chou` ↔ `周杰伦`, `WeiBird` ↔ `韦礼安`),
    /// never for generic English titles against an unrelated Chinese artist (`曹杨` vs `Ruel` on `"Say"`).
    private static func allowCrossScriptMatch(
        matchedTitle: String,
        targetScripts: Set<ArtistScript>,
        candidateScripts: Set<ArtistScript>,
        durationDiff: TimeInterval?
    ) -> Bool {
        guard !matchedTitle.isEmpty else { return false }
        if containsCJK(matchedTitle) {
            if matchedTitle.count == 1 {
                guard let durationDiff, durationDiff <= 2.5, targetScripts != [.han] else { return false }
                return true
            }
            if let durationDiff {
                return durationDiff <= 6
            }
            return true
        }

        // Non-CJK (Latin) title: a Chinese artist on YTM won't be listed purely under an unrelated Western
        // name on NetEase/QQ; for Latin→CJK (`Kenshi Yonezu` ↔ `米津玄師` on `"Lemon"`), require specific title + tight duration.
        if targetScripts == [.han] && candidateScripts == [.latin] {
            return false
        }
        guard matchedTitle.count >= 5, let durationDiff, durationDiff <= 2.5 else { return false }
        return true
    }

    private static func artistProfile(_ rawArtists: [String]) -> ArtistProfile {
        var tokens: Set<String> = []
        var cjkTokens: Set<String> = []
        var latinWordGroups: [(words: [String], fromMixed: Bool)] = []
        var romanizedForms: Set<String> = []
        var scripts: Set<ArtistScript> = []

        for rawArtist in rawArtists {
            let cleaned = cleanArtist(rawArtist)
                .replacing(/\s+(?:feat\.?|ft\.?)\s+/.ignoresCase(), with: ",")
            for rawPart in cleaned.split(whereSeparator: { ",&/、·;×".contains($0) }) {
                let part = String(rawPart).trimmingCharacters(in: .whitespacesAndNewlines)
                let normalized = normalize(part)
                guard !normalized.isEmpty else { continue }
                tokens.insert(normalized)
                scripts.formUnion(detectScripts(normalized))

                let cjk = String(normalized.unicodeScalars.filter { isCJKScalar($0) })
                let nonCJK = String(normalized.unicodeScalars.filter { !isCJKScalar($0) })
                if !cjk.isEmpty {
                    cjkTokens.insert(cjk)
                    // Extract Han prefix/run from mixed Han+Kana names (e.g. `"宇多田ヒカル"` -> `"宇多田"`).
                    let hanOnly = String(cjk.unicodeScalars.filter { isHanScalar($0) })
                    if hanOnly.count >= 2 && hanOnly != cjk {
                        cjkTokens.insert(hanOnly)
                    }
                    if let roman = romanize(cjk), roman.count >= 4 {
                        romanizedForms.insert(roman)
                    }
                }

                if !cjk.isEmpty && !nonCJK.isEmpty {
                    tokens.insert(cjk)
                    if nonCJK.count >= 3 {
                        tokens.insert(nonCJK)
                        let mixedWords = latinWords(from: part)
                        if !mixedWords.isEmpty {
                            latinWordGroups.append((mixedWords, true))
                        }
                    }
                } else if cjk.isEmpty {
                    let words = latinWords(from: part)
                    if !words.isEmpty {
                        latinWordGroups.append((words, false))
                    }
                    // Allow Western/East-Asian first-last name reversal (`"Utada Hikaru"` ↔ `"Hikaru Utada"`,
                    // `"Ronghao Li"` ↔ `"李荣浩"`), splitting only on whitespace so `"A-Lin"` does not invert.
                    let spaceWords = part.split(whereSeparator: \.isWhitespace)
                        .map { normalize(String($0)) }
                        .filter { !$0.isEmpty }
                    if spaceWords.count == 2 {
                        let forward = spaceWords[0] + spaceWords[1]
                        let reversed = spaceWords[1] + spaceWords[0]
                        if forward.count >= 4 { romanizedForms.insert(forward) }
                        if reversed.count >= 4 { romanizedForms.insert(reversed) }
                    } else if normalized.count >= 4 {
                        romanizedForms.insert(normalized)
                    }
                }
            }
        }
        return ArtistProfile(
            tokens: tokens,
            cjkTokens: cjkTokens,
            latinWordGroups: latinWordGroups,
            romanizedForms: romanizedForms,
            scripts: scripts
        )
    }

    private static func isLatinArtistSubset(
        _ a: (words: [String], fromMixed: Bool),
        _ b: (words: [String], fromMixed: Bool)
    ) -> Bool {
        let (short, long) = a.words.count <= b.words.count ? (a, b) : (b, a)
        guard !short.words.isEmpty, short.words.count < long.words.count else { return false }
        if short.words.count == 1 {
            let word = short.words[0]
            let minChars = short.fromMixed ? 3 : 4
            guard word.count >= minChars, !genericLatinArtistWords.contains(word) else { return false }
        }
        let longSet = Set(long.words)
        return short.words.allSatisfy { longSet.contains($0) }
    }

    private static func wordTokens(_ text: String) -> [String] {
        toSimplified(text)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split { !($0.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) }) }
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    private static func latinWords(from text: String) -> [String] {
        let latinOnly = String(text.unicodeScalars.map { isCJKScalar($0) ? " " : Character($0) })
        return wordTokens(latinOnly).filter { $0.unicodeScalars.contains(where: { isLatinScalar($0) }) }
    }

    private static func containsContiguousSubsequence(_ haystack: [String], _ needle: [String]) -> Bool {
        guard !needle.isEmpty, needle.count <= haystack.count else { return false }
        for start in 0...(haystack.count - needle.count) where Array(haystack[start..<(start + needle.count)]) == needle {
            return true
        }
        return false
    }

    private static func romanize(_ text: String) -> String? {
        guard let latin = text.applyingTransform(.toLatin, reverse: false) else { return nil }
        let normalized = normalize(latin)
        return normalized.isEmpty ? nil : normalized
    }

    private static func detectScripts(_ text: String) -> Set<ArtistScript> {
        var scripts: Set<ArtistScript> = []
        for scalar in text.unicodeScalars {
            if isHanScalar(scalar) {
                scripts.insert(.han)
            } else if isKanaScalar(scalar) {
                scripts.insert(.kana)
            } else if isHangulScalar(scalar) {
                scripts.insert(.hangul)
            } else if isLatinScalar(scalar) {
                scripts.insert(.latin)
            }
        }
        return scripts
    }

    private static func normalize(_ text: String) -> String {
        toSimplified(text)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
    }

    private static func toSimplified(_ text: String) -> String {
        text.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? text
    }

    /// Converts Traditional Chinese search terms to Simplified Chinese while leaving Japanese/Korean untouched.
    private static func queryFriendly(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, containsHanOnlyCJK(trimmed) else { return trimmed }
        return toSimplified(trimmed)
    }

    private static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isCJKScalar)
    }

    private static func containsHanOnlyCJK(_ text: String) -> Bool {
        var hasHan = false
        for scalar in text.unicodeScalars {
            if isHanScalar(scalar) {
                hasHan = true
            } else if isKanaScalar(scalar) || isHangulScalar(scalar) {
                return false
            }
        }
        return hasHan
    }

    private static func isHanScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0x20000...0x2A6DF: true
        default: false
        }
    }

    private static func isKanaScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3040...0x30FF, 0x31F0...0x31FF: true
        default: false
        }
    }

    private static func isHangulScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0xAC00...0xD7AF, 0x1100...0x11FF: true
        default: false
        }
    }

    private static func isLatinScalar(_ scalar: Unicode.Scalar) -> Bool {
        (0x41...0x5A).contains(scalar.value) || (0x61...0x7A).contains(scalar.value)
    }

    private static func isCJKScalar(_ scalar: Unicode.Scalar) -> Bool {
        isHanScalar(scalar) || isKanaScalar(scalar) || isHangulScalar(scalar)
    }
}

extension Pages {
    /// Parses both NetEase `/api/cloudsearch/pc` (`ar`, `dt`, `alia`, `tns`) and `/api/search/get/web`
    /// (`artists`, `duration`, `alias`, `transNames`) responses.
    static func neteaseCandidates(_ v: JSON) -> [LyricsCandidate] {
        v["result"]["songs"].array.compactMap { song in
            guard let id = song["id"].int, let name = song["name"].string else { return nil }
            let artistNodes = !song["ar"].array.isEmpty ? song["ar"].array : song["artists"].array
            let artists = artistNodes.flatMap { artist -> [String] in
                let base = [artist["name"].string].compactMap(\.self)
                let aliases = artist["alias"].array.compactMap(\.string)
                let tns = artist["tns"].array.compactMap(\.string)
                return base + aliases + tns
            }
            let titleAliases = (song["alia"].array + song["alias"].array + song["tns"].array + song["transNames"].array)
                .compactMap(\.string)
            let rawDuration = song["dt"].double ?? song["duration"].double
            let duration = rawDuration.map { $0 / 1000.0 }
            return LyricsCandidate(
                id: String(id),
                title: name,
                titleAliases: titleAliases,
                artists: artists,
                duration: duration
            )
        }
    }

    /// Parses both QQ Music `musicu.fcg` (`req.data.body.song.list`) and `client_search_cp` (`data.song.list`).
    static func qqMusicCandidates(_ v: JSON) -> [LyricsCandidate] {
        let rpcList = v["req"]["data"]["body"]["song"]["list"].array
        let list = !rpcList.isEmpty ? rpcList : v["data"]["song"]["list"].array
        return list.compactMap { song in
            let mid = song["mid"].string ?? song["songmid"].string
            let name = song["name"].string ?? song["songname"].string ?? song["title"].string
            guard let mid, !mid.isEmpty, let name, !name.isEmpty else { return nil }
            let singers = song["singer"].array.flatMap { singer -> [String] in
                [singer["name"].string, singer["title"].string].compactMap(\.self)
            }
            let aliases = [song["subtitle"].string, song["title"].string]
                .compactMap(\.self)
                .filter { !$0.isEmpty && $0 != name }
            let duration = song["interval"].double
            return LyricsCandidate(
                id: mid,
                title: name,
                titleAliases: aliases,
                artists: singers,
                duration: duration
            )
        }
    }

    /// NetEase Cloud Music `/api/song/lyric` response: `lrc.lyric` + optional `tlyric.lyric`.
    static func neteaseLyrics(_ v: JSON) -> Lyrics? {
        if v["nolyric"].bool == true || v["uncollected"].bool == true { return nil }
        guard let original = v["lrc"]["lyric"].string, !original.isEmpty else { return nil }
        let translation = v["tlyric"]["lyric"].string
        return mergedLRC(original: original, translation: translation, source: "NetEase Cloud Music")
    }

    /// QQ Music lyric response: either `musicu` `GetPlayLyricInfo` (`req.data.lyric` + `trans`, base64)
    /// or `fcg_query_lyric_new.fcg` (`lyric` + `trans`, plain or base64).
    static func qqMusicLyrics(_ v: JSON) -> Lyrics? {
        let rpcData = v["req"]["data"]
        let isRPC = !rpcData["lyric"].string.isNilOrEmpty
        let rawOriginal = isRPC ? rpcData["lyric"].string : v["lyric"].string
        let rawTranslation = isRPC ? rpcData["trans"].string : v["trans"].string
        guard let rawOriginal, !rawOriginal.isEmpty else { return nil }
        let original = decodeQQText(rawOriginal, forceBase64: isRPC)
        guard !original.isEmpty else { return nil }
        let translation = rawTranslation.map { decodeQQText($0, forceBase64: isRPC) }
        return mergedLRC(original: original, translation: translation, source: "QQ Music")
    }

    private static func decodeQQText(_ raw: String, forceBase64: Bool) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let decoded: String
        if forceBase64 {
            if let data = Data(base64Encoded: trimmed, options: .ignoreUnknownCharacters),
               let text = String(data: data, encoding: .utf8) {
                decoded = text
            } else {
                decoded = raw
            }
        } else if !trimmed.contains("["), !trimmed.contains("\n"), !trimmed.contains(" "),
                  let data = Data(base64Encoded: trimmed),
                  let text = String(data: data, encoding: .utf8),
                  text.contains("[") || text.contains("\n") {
            decoded = text
        } else {
            decoded = raw
        }
        return decodeHTMLEntities(decoded)
    }

    /// Parses timed LRC and merges optional timestamp-aligned Chinese translations onto matching lines.
    static func mergedLRC(original: String, translation: String?, source: String) -> Lyrics? {
        let primary = stripTrailingPromo(lrc(original))
        if !primary.isEmpty {
            let nonEmpty = primary.filter { !$0.text.isEmpty }
            if isInstrumentalNotice(nonEmpty.map(\.text)) { return nil }
            let translated = translation.map(lrc)?.filter {
                let t = $0.text.trimmingCharacters(in: .whitespacesAndNewlines)
                return !t.isEmpty && t != "//" && !isCreditHeaderLine(t)
            } ?? []
            let lines: [Lyrics.Line]
            if translated.isEmpty {
                lines = primary
            } else {
                lines = primary.map { line -> Lyrics.Line in
                    guard let start = line.start, !line.text.isEmpty else { return line }
                    let match = translated.min { a, b in
                        abs((a.start ?? .infinity) - start) < abs((b.start ?? .infinity) - start)
                    }
                    guard let match, let matchStart = match.start, abs(matchStart - start) <= 0.45,
                          match.text.caseInsensitiveCompare(line.text) != .orderedSame else {
                        return line
                    }
                    return Lyrics.Line(text: line.text, start: start, translation: match.text)
                }
            }
            return Lyrics(lines: stripLeadingCredits(lines), source: source)
        }

        // Plain untimed fallback if there are no LRC timestamps.
        let plain = original.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { row in
                guard !row.isEmpty else { return false }
                if row.hasPrefix("[") && row.hasSuffix("]") { return false }
                if row.hasPrefix("{") && row.hasSuffix("}") { return false }
                return true
            }
        guard !plain.isEmpty, !isInstrumentalNotice(plain) else { return nil }
        let plainLines = plain.map { Lyrics.Line(text: $0, start: nil) }
        return Lyrics(lines: stripLeadingCredits(plainLines), source: source)
    }

    /// Drops NetEase promotional footers placed at artificial timestamps (`[98:59.xxx]` / `[99:00.xxx]`)
    /// and trailing copyright disclaimers.
    private static func stripTrailingPromo(_ lines: [Lyrics.Line]) -> [Lyrics.Line] {
        var result = lines
        if let lastRealTime = result.last(where: { ($0.start ?? 0) < 3600 })?.start,
           lastRealTime < 1800 {
            let filtered = result.filter { ($0.start ?? 0) < 3600 }
            if !filtered.isEmpty { result = filtered }
        }
        while let last = result.last, isCopyrightNotice(last.text) {
            result.removeLast()
        }
        return result.isEmpty ? lines : result
    }

    /// Removes noisy metadata/credit lines (`作词 : ...`, `作曲 : ...`, `编曲 : ...`, copyright disclaimers,
    /// and QQ's leading `Song - Artist` header when followed by credits) before the actual first verse,
    /// while leaving lyrics inside the song untouched.
    static func stripLeadingCredits(_ lines: [Lyrics.Line]) -> [Lyrics.Line] {
        var index = 0
        var strippedAny = false
        if lines.count >= 2 {
            let first = lines[0].text.trimmingCharacters(in: .whitespacesAndNewlines)
            let second = lines[1].text.trimmingCharacters(in: .whitespacesAndNewlines)
            if first.contains(" - ") && isCreditHeaderLine(second) {
                strippedAny = true
                index = 1
            }
        }
        while index < lines.count {
            let text = lines[index].text.trimmingCharacters(in: .whitespacesAndNewlines)
            if isCreditHeaderLine(text) {
                strippedAny = true
                index += 1
            } else if strippedAny && text.isEmpty {
                index += 1
            } else {
                break
            }
        }
        guard strippedAny else { return lines }
        let remaining = Array(lines[index...])
        let remainingContentCount = remaining.count { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return remainingContentCount >= 2 ? remaining : lines
    }

    private static func isCreditHeaderLine(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        if isCopyrightNotice(text) { return true }
        let simplified = text.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? text
        // Collapse extra spaces inside spaced CJK credit keys like "吉  他：关天天" or "混  音：刘城函".
        let normalized: String
        if let delimiter = simplified.firstIndex(where: { ":：/／".contains($0) }) {
            let prefix = simplified[..<delimiter]
            let isCJKPrefix = prefix.unicodeScalars.contains { scalar in
                (0x4E00...0x9FFF).contains(scalar.value)
            }
            if isCJKPrefix {
                normalized = prefix.filter { !$0.isWhitespace } + simplified[delimiter...]
            } else {
                normalized = simplified
            }
        } else {
            normalized = simplified
        }
        let pattern = #/^(?:作词|词|作曲|曲|词曲|编曲|制作人|制作|制作协力|制作统筹|制作公司|音乐制作|音乐制作人|音乐制作公司|音乐统筹|项目统筹|项目协力|项目总监|监制|总监制|联合监制|执行监制|混音|混音师|混音工程|混音工程师|混音棚|混音室|母带|母带处理|母带工程|母带工程师|母带制作|母带棚|母带室|录音|录音师|录音棚|录音室|录音工程|录音制作|录音助理|人声录音|人声录音师|人声录音棚|人声录音室|人声编辑|音频编辑|修音|和声|和声编写|和声设计|和声演唱|合声|合声编写|合声设计|合声演唱|合音|伴唱|配唱|配唱制作人|声乐指导|吉他|木吉他|电吉他|贝斯|鼓|钢琴|键盘|弦乐|弦乐编写|弦乐团|弦乐录音|弦乐录音师|弦乐录音棚|弦乐录音室|弦乐监制|弦乐指挥|管弦乐|独奏|小提琴|中提琴|大提琴|笛子|古筝|二胡|琵琶|唢呐|萨克斯|小号|打击乐|合成器|统筹|企划|总策划|出品|出品人|出品监制|联合出品|出品发行|发行|发行方|发行公司|宣发|宣传|宣传营销|营销推广|策划|鸣谢|封面|封面设计|文案|翻译|译词|歌词翻译|歌词校对|时间轴|演唱|原唱|翻唱|歌手|音乐总监|视觉|视觉设计|版权|版权运营|词版权[^:：]*|曲版权[^:：]*|录音作品[^:：]*|OP|SP|Lyricist|Lyrics(?:\s+by)?|Composer|Composed\s+by|Arranger|Arranged\s+by|Arrangement|Producer|Produced\s+by|Mixed\s+by|Mixing|Mastered\s+by|Mastering|Recording|Vocals?|Guitar|Bass|Drums|Piano|Strings)\s*[:：/／]/#.ignoresCase()
        return normalized.firstMatch(of: pattern) != nil
    }

    private static func isCopyrightNotice(_ text: String) -> Bool {
        let simplified = text.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? text
        if simplified.contains("未经著作权人") || simplified.contains("禁止用于人工智能") {
            return true
        }
        return simplified.contains("未经授权")
            && (simplified.contains("严禁") || simplified.contains("违者必究") || simplified.contains("禁止"))
    }

    private static func isInstrumentalNotice(_ lines: [String]) -> Bool {
        guard lines.count <= 2 else { return false }
        let joined = lines.joined(separator: " ")
        return joined.contains("纯音乐") || joined.contains("没有填词")
    }

    static func decodeHTMLEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let decodedNumeric = text
            .replacing(/&#(\d+);/) { match -> String in
                guard let code = UInt32(match.1), let scalar = Unicode.Scalar(code) else { return String(match.0) }
                return String(scalar)
            }
            .replacing(/&#[xX]([0-9a-fA-F]+);/) { match -> String in
                guard let code = UInt32(match.1, radix: 16), let scalar = Unicode.Scalar(code) else {
                    return String(match.0)
                }
                return String(scalar)
            }
        return decodedNumeric
            .replacing("&apos;", with: "'")
            .replacing("&quot;", with: "\"")
            .replacing("&lt;", with: "<")
            .replacing("&gt;", with: ">")
            .replacing("&nbsp;", with: " ")
            .replacing("&amp;", with: "&")
    }
}

private extension Optional where Wrapped == String {
    var isNilOrEmpty: Bool {
        switch self {
        case .some(let value): value.isEmpty
        case .none: true
        }
    }
}
