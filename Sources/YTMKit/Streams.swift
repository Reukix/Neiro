import Foundation

/// Stream resolution, as ytm-rs does it: anonymously, as the visionOS client (its plain itag 140
/// file, or its HLS manifest where googlevideo cuts files off at 1 MiB), then iOS Producer for
/// "Made for Kids" songs. The account's own music.youtube.com player (its `n`/`sig` challenges
/// solved by `ChallengeSolver`) only for what those refuse (Premium-only, age-restricted, a region
/// block): it streams with no PO token, which a browser always has, so it's asked as little as can be.
/// To play (`opus`), the anonymous clients' Opus (itag 251, ~130 kbps) where the song has it: the same
/// bitrate as AAC's 140, but better sounding. Downloads keep to AAC, saved as .m4a.
extension YTMClient {
    /// googlevideo refuses visionOS file bytes past this offset on networks in a PO-token
    /// experiment (Nov 2026); HLS segments still play there.
    static let cutOffOffset: Int64 = 1 << 20

    func resolveStream(videoID: String, opus: Bool = false) async throws -> ResolvedStream {
        try await resolveStream(videoID: videoID, quality: opus ? .high : .standard, allowOpus: opus)
    }

    func resolveStream(videoID: String, quality: AudioQuality, allowOpus: Bool = true) async throws -> ResolvedStream {
        // For `.highest` with a signed-in Premium account, prefer 256 kbps AAC (itag 141) first.
        if quality == .highest, auth != nil, isPremium != false,
           cutOff[ClientProfile.webRemix.cacheKey] != true,
           let premium = try await accountStream(videoID, preferredItags: [141]) {
            return premium
        }
        do {
            return try await anonymousStream(videoID, quality: quality, allowOpus: allowOpus)
        } catch is CancellationError {
            throw CancellationError()
        } catch let anonymousError {
            let webItags = quality == .highest ? [141, 140] : (quality == .low ? [139, 140] : [140])
            if auth != nil {
                return try await authenticatedFallbackStream(
                    videoID,
                    preferredItags: webItags,
                    originalError: anonymousError
                )
            }
            // Signed out: also try anonymous `tv_samsung` (matching yt-dlp's default client list)
            // before surfacing a visionOS refusal.
            if let tvStream = try? await solvedStream(
                videoID: videoID,
                as: .tvSamsung,
                preferredItags: webItags,
                allowHLS: true,
                preferHLS: false
            ) {
                return tvStream
            }
            throw anonymousError
        }
    }

    /// The account's `WEB_REMIX` stream (used for Premium 256 kbps AAC `itag 141`), or nil where unavailable.
    private func accountStream(_ videoID: String, preferredItags: [Int] = [140]) async throws -> ResolvedStream? {
        guard auth != nil, isPremium != false, cutOff[ClientProfile.webRemix.cacheKey] != true else { return nil }
        do {
            return try await solvedStream(
                videoID: videoID,
                as: .webRemix,
                preferredItags: preferredItags,
                allowHLS: false,
                preferHLS: false
            )
        } catch YTMError.signedOut {
            throw YTMError.signedOut
        } catch {
            return nil
        }
    }

    /// Signed-in fallback chain for BOTH free (non-Premium) and Premium Google accounts when anonymous
    /// `visionOS` / `iosProducer` are refused (e.g. `LOGIN_REQUIRED` bot check on proxy/VPN IPs, age
    /// restriction, or region/account-gated tracks):
    /// - `tv_downgraded` (`TVHTML5`, 8-digit STS `tcl`, `yt-dlp`'s primary `_DEFAULT_AUTHED_CLIENTS`):
    ///   supports cookies and requires no GVS PO token even without Premium.
    /// - `tv_samsung` (`TVHTML5`, 5-digit STS): supports cookies, no GVS PO token required.
    /// - `web_safari` / `mweb` (`WEB` Safari / `MWEB` iPad Safari): return `hlsManifestUrl` on signed-in
    ///   sessions requiring no GVS PO token even without Premium.
    /// - `web_remix` (`WEB_REMIX`): native Music web client (full files for Premium, HLS fallback if present).
    private func authenticatedFallbackStream(
        _ videoID: String,
        preferredItags: [Int],
        originalError: Error
    ) async throws -> ResolvedStream {
        var lastAuthedError: Error?
        var webRemixSignedOut = false
        var allSignedOut = true
        let candidates: [(ClientProfile, preferHLS: Bool)] = isPremium == true
            ? [(.webRemix, false), (.tvDowngraded, false), (.tvSamsung, false), (.webSafari, false), (.mweb, false)]
            : [(.tvDowngraded, false), (.tvSamsung, false), (.webSafari, true), (.mweb, true), (.webRemix, false)]

        for (profile, preferHLS) in candidates {
            try Task.checkCancellation()
            do {
                return try await solvedStream(
                    videoID: videoID,
                    as: profile,
                    preferredItags: preferredItags,
                    allowHLS: true,
                    preferHLS: preferHLS
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch YTMError.signedOut {
                if profile.name == ClientProfile.webRemix.name {
                    webRemixSignedOut = true
                }
            } catch {
                allSignedOut = false
                // Keep a more informative signed-in refusal (e.g. premiumOnly / ageRestricted / unplayable)
                // over an anonymous `loginRequired` bot check.
                if lastAuthedError == nil {
                    lastAuthedError = error
                }
            }
        }

        if webRemixSignedOut || allSignedOut {
            throw YTMError.signedOut
        }
        if case YTMError.loginRequired = originalError, let lastAuthedError {
            throw lastAuthedError
        }
        throw originalError
    }

    /// visionOS, then iOS Producer for what visionOS refuses ("Made for Kids" or bot-check), with no account visitor ID.
    private func anonymousStream(_ videoID: String, quality: AudioQuality, allowOpus: Bool) async throws -> ResolvedStream {
        let visitorData = await anonymousVisitorData()
        do {
            let player = try await player(videoID, as: .visionOS, visitorData: visitorData)
            return try await stream(from: player, client: .visionOS, quality: quality, allowOpus: allowOpus)
        } catch let error as YTMError {
            switch error {
            case .unplayable, .loginRequired:
                // visionOS answers a "Made for Kids" song as unplayable and may hit a bot check on some IPs;
                // try iOS Producer before falling back to signed-in clients.
                guard let player = try? await player(videoID, as: .iosProducer, visitorData: visitorData),
                      let stream = try? await stream(from: player, client: .iosProducer, quality: quality, allowOpus: allowOpus) else {
                    throw error
                }
                return stream
            default:
                throw error
            }
        }
    }

    /// `/player` on www.youtube.com as an app client, refusals thrown as typed errors.
    func player(_ videoID: String, as profile: ClientProfile, visitorData: String) async throws -> JSON {
        var client = profile.device
        client["clientName"] = .string(profile.name)
        client["clientVersion"] = .string(profile.version)
        client["userAgent"] = .string(profile.userAgent)
        // English whatever the app's language: refusal reasons are matched as English text.
        client["hl"] = "en"
        client["gl"] = .string(context.gl)
        if !visitorData.isEmpty { client["visitorData"] = .string(visitorData) }
        let url = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false")!
        var request = Self.jsonRequest(url, [
            "context": ["client": .object(client)],
            "videoId": .string(videoID),
            "contentCheckOk": true,
            "racyCheckOk": true,
        ])
        request.setValue(profile.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(String(profile.id), forHTTPHeaderField: "X-YouTube-Client-Name")
        request.setValue(profile.version, forHTTPHeaderField: "X-YouTube-Client-Version")
        if !visitorData.isEmpty { request.setValue(visitorData, forHTTPHeaderField: "X-Goog-Visitor-Id") }
        request.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
        let response = try await send(request)
        if let error = Self.playabilityError(response["playabilityStatus"]) { throw error }
        return response
    }

    /// The account's path: `/player` as music.youtube.com's web client, signed, with the player
    /// version's STS; itag 140, with its challenges solved. Anonymous or without Premium,
    /// googlevideo refuses these files past ~1 MiB (no PO token), which `isCutOff` at the file's
    /// end catches.
    func webStream(videoID: String, preferredItags: [Int] = [140]) async throws -> ResolvedStream {
        try await solvedStream(
            videoID: videoID,
            as: .webRemix,
            preferredItags: preferredItags,
            allowHLS: false,
            preferHLS: false,
            verifyCutOff: false
        )
    }

    /// Resolves a stream from a JS-challenged client (`tv_samsung`, `web_remix`, `web_safari`), solving
    /// `n`/`sig` via `ChallengeSolver`, probing for GVS 1 MiB cut-off, and falling back to HLS where available.
    private func solvedStream(
        videoID: String,
        as profile: ClientProfile,
        preferredItags: [Int],
        allowHLS: Bool,
        preferHLS: Bool,
        verifyCutOff: Bool = true
    ) async throws -> ResolvedStream {
        let player = try await webPlayer(videoID, as: profile)
        let tracking = Self.tracking(player)
        var hls = Self.hlsStream(player)
        hls?.tracking = tracking

        if Self.isLive(player) {
            if allowHLS, var hls {
                hls.isLive = true
                return hls
            }
            throw YTMError.noAudioStream
        }

        if allowHLS, preferHLS, let hls {
            return hls
        }

        if cutOff[profile.cacheKey] != true,
           let format = preferredItags.lazy.compactMap({ Self.audioFormat(player, itag: $0) }).first
               ?? Self.audioFormat(player, itag: 140)
               ?? Self.fallbackAudioMP4Format(player),
           let link = ChallengedURL(format: format) {
            let answers = try await solver.solve(
                n: link.n.map { [$0] } ?? [],
                sig: link.sig.map { [$0] } ?? [],
                variant: profile.solverVariant
            )
            if let url = link.solved(answers) {
                var stream = Self.fileStream(format, url: url, player: player)
                stream.tracking = tracking
                if !verifyCutOff {
                    return stream
                }
                let length = stream.contentLength ?? 0
                let probeOffset: Int64 = length > Self.cutOffOffset ? max(Self.cutOffOffset, length - 1024) : 0
                let fileCutOff = await isCutOff(stream, client: profile, at: probeOffset, allowShortProbe: true)
                if !fileCutOff {
                    return stream
                }
            }
        }

        if allowHLS, let hls {
            return hls
        }
        throw YTMError.noAudioStream
    }

    /// The web/TV client's `/player`. Without the player version's STS it answers "The page
    /// needs to be reloaded". Always asks in English so refusal reasons match `playabilityError`.
    func webPlayer(_ videoID: String, as profile: ClientProfile = .webRemix) async throws -> JSON {
        let sts = try await solver.signatureTimestamp(for: profile.solverVariant)
        let player = try await call("player", [
            "videoId": .string(videoID),
            "playbackContext": ["contentPlaybackContext": [
                "html5Preference": "HTML5_PREF_WANTS", "signatureTimestamp": .number(Double(sts)),
            ]],
            "contentCheckOk": true,
            "racyCheckOk": true,
        ], as: profile, hlOverride: "en")
        if let error = Self.playabilityError(player["playabilityStatus"]) { throw error }
        return player
    }

    /// The file (Opus, if asked for and there is one), unless it's cut off here and there's HLS to play
    /// instead; always HLS when live (a live stream's itag 140 is its live edge, which AVPlayer can't play
    /// as a file). The cut-off is probed on the file that would play: a refused Opus file's AAC can pass.
    func stream(from player: JSON, client: ClientProfile, opus: Bool = false) async throws -> ResolvedStream {
        try await stream(from: player, client: client, quality: opus ? .high : .standard, allowOpus: opus)
    }

    func stream(
        from player: JSON,
        client: ClientProfile,
        quality: AudioQuality,
        allowOpus: Bool = true
    ) async throws -> ResolvedStream {
        let hls = Self.hlsStream(player)
        if Self.isLive(player) {
            guard var hls else { throw YTMError.noAudioStream }
            hls.isLive = true
            return hls
        }

        let selectedFile: ResolvedStream?
        switch quality {
        case .highest:
            if let aac256 = Self.fileStream(player, itag: 141) {
                selectedFile = aac256
            } else if allowOpus, let opus251 = await opusStream(player, itag: 251) {
                selectedFile = opus251
            } else {
                selectedFile = Self.fileStream(player, itag: 140)
            }
        case .high:
            let opusFile = allowOpus ? await opusStream(player, itag: 251) : nil
            selectedFile = opusFile ?? Self.fileStream(player, itag: 140)
        case .standard:
            selectedFile = Self.fileStream(player, itag: 140)
        case .low:
            if let aacLow = Self.fileStream(player, itag: 139) {
                selectedFile = aacLow
            } else if allowOpus, let opus70 = await opusStream(player, itag: 250) {
                selectedFile = opus70
            } else if allowOpus, let opus50 = await opusStream(player, itag: 249) {
                selectedFile = opus50
            } else {
                selectedFile = Self.fileStream(player, itag: 140)
            }
        }

        guard let file = selectedFile else {
            guard let hls else { throw YTMError.noAudioStream }
            return hls
        }
        if await isCutOff(file, client: client) {
            if let hls { return hls }
            throw YTMError.noAudioStream
        }
        return file
    }

    /// Opus WebM (`itag 251` ~160k, `250` ~70k, or `249` ~50k) with its fMP4 remux playlist, read
    /// from the WebM header and index; nil where unavailable so AAC plays instead.
    func opusStream(_ player: JSON, itag: Int = 251) async -> ResolvedStream? {
        guard let f = Self.audioFormat(player, itag: itag), let url = URL(string: f["url"].string ?? ""),
              let length = f["contentLength"].string.flatMap({ Int64($0) }),
              let index = Self.byteRange(f["indexRange"]),
              let head = try? await bytes(of: url, 0...index.upperBound, timeout: 10),
              let remux = OpusRemux.head(head, fileLength: length) else { return nil }
        var stream = Self.fileStream(f, url: url, player: player)
        stream.opus = remux
        stream.segments = remux.segments
        stream.playlist = Self.opusPlaylist(remux.segments)
        return stream
    }

    /// Whether googlevideo refuses this client's file bytes past 1 MiB on this network: one
    /// ranged GET at `offset`, just past the mark by default (403 there means cut off).
    /// ponytail: probed once per client and visitor ID (`fileRefused` renews it); per song if networks flip mid-run.
    func isCutOff(
        _ file: ResolvedStream,
        client: ClientProfile,
        at offset: Int64 = cutOffOffset,
        allowShortProbe: Bool = false
    ) async -> Bool {
        let length = file.contentLength ?? 0
        if !allowShortProbe {
            guard length > Self.cutOffOffset else { return false }
        }
        if let known = cutOff[client.cacheKey] { return known }
        let end = length > 0 ? min(offset + 1023, length - 1) : offset + 1023
        guard offset <= end else { return false }
        var request = URLRequest(url: file.url, timeoutInterval: 10)
        request.httpShouldHandleCookies = false
        request.setValue(client.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("bytes=\(offset)-\(end)", forHTTPHeaderField: "Range")
        // Offline or odd answers: no verdict, and the file is tried.
        guard let (_, response) = try? await session.dataWithTLSRetry(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode,
              status == 403 || (200..<300).contains(status) else { return false }
        cutOff[client.cacheKey] = status == 403
        return status == 403
    }

    /// googlevideo refused an app client's file partway (`opusFragment` threw `YTMError.http`). Seen Dec 2026: a
    /// run's visitor ID held to each file's first ~1 MiB while new ones got every byte, which `isCutOff`'s probe
    /// (then of the AAC file only) let through. The first time, the anonymous visitor ID goes, so the next stream
    /// is asked for, and probed, under a new one; after that, these clients' files count as cut off and their HLS
    /// plays, for the rest of the run.
    /// ponytail: one new visitor ID per run; any later refusal (an expired URL's too) means HLS until relaunch.
    public func fileRefused() {
        if renewedVisitor {
            for client in [ClientProfile.visionOS, .iosProducer] { cutOff[client.cacheKey] = true }
        } else {
            renewedVisitor = true
            anonymousWeb = nil
            if auth == nil { web = nil }   // signed out, they ask with webConfig's visitor ID
            for client in [ClientProfile.visionOS, .iosProducer] { cutOff[client.cacheKey] = nil }   // probed again
        }
    }

    // MARK: Reading the player response

    /// An audio file stream (`itag 141` AAC 256k, `140` AAC 128k, `139` AAC 48k) with a plain URL.
    static func fileStream(_ player: JSON, itag: Int = 140) -> ResolvedStream? {
        guard let f = audioFormat(player, itag: itag), let url = URL(string: f["url"].string ?? "") else { return nil }
        return fileStream(f, url: url, player: player)
    }

    /// An itag's format. A dubbed video lists each itag once per language: the original
    /// track, else the default one.
    static func audioFormat(_ player: JSON, itag: Int) -> JSON? {
        let formats = player["streamingData"]["adaptiveFormats"].array.filter { $0["itag"].int == itag }
        return formats.first(where: isOriginalTrack)
            ?? formats.first(where: { $0["audioTrack"]["audioIsDefault"].bool == true }) ?? formats.first
    }

    /// Fallback audio-only MP4 format if none of the preferred itags are listed.
    static func fallbackAudioMP4Format(_ player: JSON) -> JSON? {
        let formats = player["streamingData"]["adaptiveFormats"].array.filter {
            ($0["mimeType"].string ?? "").lowercased().hasPrefix("audio/mp4")
        }
        return formats.first(where: isOriginalTrack)
            ?? formats.first(where: { $0["audioTrack"]["audioIsDefault"].bool == true }) ?? formats.first
    }

    static func fileStream(_ f: JSON, url: URL, player: JSON) -> ResolvedStream {
        ResolvedStream(
            url: url, isHLS: false, mimeType: f["mimeType"].string ?? "audio/mp4",
            itag: f["itag"].int,
            bitrate: f["averageBitrate"].int ?? f["bitrate"].int,
            contentLength: f["contentLength"].string.flatMap { Int64($0) },
            duration: f["approxDurationMs"].double.map { $0 / 1000 } ?? player["videoDetails"]["lengthSeconds"].double,
            loudnessDb: f["loudnessDb"].double ?? trackLoudness(player),
            expiresAt: expiry(url), hlsURL: hlsURL(player),
            initRange: byteRange(f["initRange"]), indexRange: byteRange(f["indexRange"])
        )
    }

    static func byteRange(_ range: JSON) -> ClosedRange<Int64>? {
        guard let start = range["start"].string.flatMap({ Int64($0) }),
              let end = range["end"].string.flatMap({ Int64($0) }), start <= end else { return nil }
        return start...end
    }

    static func hlsStream(_ player: JSON) -> ResolvedStream? {
        guard let url = hlsURL(player) else { return nil }
        return ResolvedStream(
            url: url, isHLS: true, mimeType: "application/vnd.apple.mpegurl", itag: nil, bitrate: nil, contentLength: nil,
            duration: player["videoDetails"]["lengthSeconds"].double, loudnessDb: trackLoudness(player),
            expiresAt: expiry(url), hlsURL: url
        )
    }

    /// On air now: a 24/7 radio or a live set ("isLive"; a finished one plays as a file).
    static func isLive(_ player: JSON) -> Bool {
        player["videoDetails"]["isLive"].bool == true
    }

    static func hlsURL(_ player: JSON) -> URL? {
        player["streamingData"]["hlsManifestUrl"].string.flatMap(URL.init(string:))
    }

    /// `xtags` is URL-safe base64 of a protobuf holding `acont=original` on a video's original
    /// audio track (`acont=dubbed` on its dubs).
    static func isOriginalTrack(_ format: JSON) -> Bool {
        guard var b64 = format["xtags"].string?.replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/") else { return false }
        b64 += String(repeating: "=", count: (4 - b64.count % 4) % 4)
        return Data(base64Encoded: b64).map { $0.range(of: Data("original".utf8)) != nil } ?? false
    }

    /// The track's loudness above YouTube's target, from `playerConfig.audioConfig`.
    static func trackLoudness(_ player: JSON) -> Double? {
        let config = player["playerConfig"]["audioConfig"]
        if let db = config["loudnessDb"].double { return db }
        guard let track = config["trackAbsoluteLoudnessLkfs"].double ?? config["perceptualLoudnessDb"].double
        else { return nil }
        return track - (config["loudnessTargetLkfs"].double ?? -14)
    }

    /// googlevideo URLs carry their expiry as `expire=<unix s>` (files) or as the path
    /// segment after `expire` (HLS manifests).
    static func expiry(_ url: URL) -> Date? {
        let path = url.pathComponents
        let raw = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .first { $0.name == "expire" }?.value
            ?? path.firstIndex(of: "expire").flatMap { path.dropFirst($0 + 1).first }
        return raw.flatMap(TimeInterval.init).map(Date.init(timeIntervalSince1970:))
    }

    /// `playabilityStatus` → a typed refusal; nil when it plays. Reasons come in English
    /// (the player is always asked with `hl=en`).
    static func playabilityError(_ status: JSON) -> YTMError? {
        let code = status["status"].string ?? "UNPLAYABLE"
        guard code != "OK" else { return nil }
        let reason = status["reason"].string
            ?? Pages.text(status["errorScreen"]["playerErrorMessageRenderer"]["reason"]) ?? code
        let lower = reason.lowercased()
        if code.hasPrefix("AGE_") || ["your age", "age-restricted", "inappropriate"].contains(where: lower.contains) {
            return .ageRestricted(reason)
        }
        if lower.contains("premium") { return .premiumOnly(reason) }
        if code == "LOGIN_REQUIRED" { return .loginRequired(reason) }
        return .unplayable(reason)
    }
}
