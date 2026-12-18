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
        if quality == .highest, let premium = try await accountStream(videoID, preferredItags: [141]) {
            return premium
        }
        do {
            return try await anonymousStream(videoID, quality: quality, allowOpus: allowOpus)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let webItags = quality == .highest ? [141, 140] : (quality == .low ? [139, 140] : [140])
            if let stream = try await accountStream(videoID, preferredItags: webItags) { return stream }
            throw error
        }
    }

    /// The account's web player's stream, or nil where it has none to give: not Premium (known,
    /// or found out by a cut-off file), refused, or failed.
    private func accountStream(_ videoID: String, preferredItags: [Int] = [140]) async throws -> ResolvedStream? {
        guard auth != nil, isPremium != false, cutOff[ClientProfile.webRemix.name] != true else { return nil }
        do {
            let stream = try await webStream(videoID: videoID, preferredItags: preferredItags)
            return await isCutOff(stream, client: .webRemix, at: (stream.contentLength ?? 0) - 1024) ? nil : stream
        } catch YTMError.signedOut {
            throw YTMError.signedOut
        } catch {
            return nil
        }
    }

    /// visionOS, then iOS Producer for what visionOS calls unplayable, with no account's visitor ID.
    private func anonymousStream(_ videoID: String, quality: AudioQuality, allowOpus: Bool) async throws -> ResolvedStream {
        let visitorData = await anonymousVisitorData()
        do {
            let player = try await player(videoID, as: .visionOS, visitorData: visitorData)
            return try await stream(from: player, client: .visionOS, quality: quality, allowOpus: allowOpus)
        } catch YTMError.unplayable(let reason) {
            // visionOS answers a "Made for Kids" song as it does a missing one; iOS Producer
            // plays the former. Otherwise the first answer stands.
            guard let player = try? await player(videoID, as: .iosProducer, visitorData: visitorData),
                  let stream = try? await stream(from: player, client: .iosProducer, quality: quality, allowOpus: allowOpus) else {
                throw YTMError.unplayable(reason)
            }
            return stream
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
        let player = try await webPlayer(videoID)
        // Live: its itag 140 is the live edge, not a file, and googlevideo refuses (403) this client's
        // HLS without the web player's token. The app clients' HLS plays: on to them.
        if Self.isLive(player) { throw YTMError.noAudioStream }
        guard let format = preferredItags.lazy.compactMap({ Self.audioFormat(player, itag: $0) }).first,
              let link = ChallengedURL(format: format) else { throw YTMError.noAudioStream }
        let answers = try await solver.solve(n: link.n.map { [$0] } ?? [], sig: link.sig.map { [$0] } ?? [])
        guard let url = link.solved(answers) else { throw ChallengeSolver.failure("unanswered challenge") }
        var stream = Self.fileStream(format, url: url, player: player)
        stream.tracking = Self.tracking(player)
        return stream
    }

    /// The web client's `/player`. Without the player version's STS it answers "The page
    /// needs to be reloaded".
    func webPlayer(_ videoID: String) async throws -> JSON {
        let sts = try await solver.signatureTimestamp()
        let player = try await call("player", [
            "videoId": .string(videoID),
            "playbackContext": ["contentPlaybackContext": [
                "html5Preference": "HTML5_PREF_WANTS", "signatureTimestamp": .number(Double(sts)),
            ]],
            "contentCheckOk": true,
            "racyCheckOk": true,
        ])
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
        if let hls, await isCutOff(file, client: client) { return hls }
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
    func isCutOff(_ file: ResolvedStream, client: ClientProfile, at offset: Int64 = cutOffOffset) async -> Bool {
        guard let length = file.contentLength, length > Self.cutOffOffset else { return false }
        if let known = cutOff[client.name] { return known }
        var request = URLRequest(url: file.url, timeoutInterval: 10)
        request.httpShouldHandleCookies = false
        request.setValue(client.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("bytes=\(offset)-\(offset + 1023)", forHTTPHeaderField: "Range")
        // Offline or odd answers: no verdict, and the file is tried.
        guard let (_, response) = try? await session.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode,
              status == 403 || (200..<300).contains(status) else { return false }
        cutOff[client.name] = status == 403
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
            for client in [ClientProfile.visionOS, .iosProducer] { cutOff[client.name] = true }
        } else {
            renewedVisitor = true
            anonymousWeb = nil
            if auth == nil { web = nil }   // signed out, they ask with webConfig's visitor ID
            for client in [ClientProfile.visionOS, .iosProducer] { cutOff[client.name] = nil }   // probed again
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
