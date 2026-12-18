import Foundation
import JavaScriptCore

/// Solves the `n` and `sig` challenges on the web player's stream URLs: yt-dlp's EJS solver
/// (`Resources/ejs`, see its README) run in JavaScriptCore against YouTube's player script.
///
/// EJS turns a player version's `base.js` (~3 MB) into a small script that fills `{n, sig}`
/// with the two functions. That takes a few seconds, so its output is kept in Caches per
/// player version; loading it again takes a fraction of a second.
actor ChallengeSolver {
    /// The player version is looked up again after this long.
    static let playerTTL: TimeInterval = 3600
    /// After a failed preparation, the Premium path waits this long before trying again.
    static let failureBackoff: TimeInterval = 600
    /// yt-dlp's recommended variant for 5-digit-STS players (`tv`): it reads the challenges
    /// out of this one.
    static let variant = "tv-player-ias.vflset/tv-player-ias.js"

    private let session: URLSession
    private let cacheDirectory: URL
    private var playerID: String?
    private var sts = 0
    private var solvers: JSContext?
    private var checkedAt: Date?
    private var failedAt: Date?
    private var preparing: Task<Void, Error>?

    init(session: URLSession, cacheDirectory: URL = ChallengeSolver.defaultCache) {
        self.session = session
        self.cacheDirectory = cacheDirectory
    }

    static var defaultCache: URL {
        URL.cachesDirectory.appending(path: "Neiro/player", directoryHint: .isDirectory)
    }

    /// The current player's signature timestamp, which the `/player` request must carry for
    /// its URLs to match these solvers.
    func signatureTimestamp() async throws -> Int {
        try await prepare()
        return sts
    }

    /// Answers to `n` and `sig` challenges, by challenge.
    func solve(n: [String], sig: [String]) async throws -> [String: String] {
        try await prepare()
        guard let result = solvers?.objectForKeyedSubscript("_result") else { throw Self.failure("no solvers") }
        var answers: [String: String] = [:]
        for (name, challenges) in [("n", n), ("sig", sig)] {
            for challenge in challenges {
                let answer = result.objectForKeyedSubscript(name).call(withArguments: [challenge])
                if let error = solvers?.exception {
                    solvers?.exception = nil
                    throw Self.failure("\(name): \(error)")
                }
                guard let answer, answer.isString, let text = answer.toString() else {
                    throw Self.failure("\(name) gave no answer")
                }
                answers[challenge] = text
            }
        }
        return answers
    }

    // MARK: Preparing a player version

    /// Ready solvers for the current player version, sharing one preparation between callers.
    private func prepare() async throws {
        if let checkedAt, Date().timeIntervalSince(checkedAt) < Self.playerTTL, solvers != nil { return }
        if let failedAt, Date().timeIntervalSince(failedAt) < Self.failureBackoff {
            throw Self.failure("waiting after a failed player preparation")
        }
        if let preparing { return try await preparing.value }
        let task = Task { try await load() }
        preparing = task
        defer { preparing = nil }
        do {
            try await task.value
            checkedAt = Date()
            failedAt = nil
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            failedAt = Date()
            throw error
        }
    }

    private func load() async throws {
        let id = try await currentPlayerID()
        if id == playerID, solvers != nil { return }
        let file = cacheDirectory.appending(path: "\(id).js")
        let code: String
        let sts: Int
        if let cached = try? String(contentsOf: file, encoding: .utf8), let (s, c) = Self.splitCache(cached) {
            (sts, code) = (s, c)
        } else {
            let url = URL(string: "https://www.youtube.com/s/player/\(id)/\(Self.variant)")!
            let script = String(bytes: try await fetch(url), encoding: .utf8) ?? ""
            guard let found = Self.signatureTimestamp(in: script) else { throw Self.failure("no STS in player \(id)") }
            (sts, code) = (found, try Self.preprocess(script))
            // Only the current version is worth keeping.
            try? FileManager.default.removeItem(at: cacheDirectory)
            try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            try? "\(sts)\n\(code)".write(to: file, atomically: true, encoding: .utf8)
        }
        solvers = try Self.solvers(code)
        playerID = id
        self.sts = sts
    }

    /// The player version every page loads now, from the iframe API script.
    private func currentPlayerID() async throws -> String {
        let script = String(bytes: try await fetch(URL(string: "https://www.youtube.com/iframe_api")!), encoding: .utf8)
        guard let id = script.flatMap(Self.playerID(inIframeAPI:)) else { throw Self.failure("no player id") }
        return id
    }

    private func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpShouldHandleCookies = false
        request.setValue(ClientProfile.safariUA, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw YTMError.http(status: status, message: url.absoluteString) }
        return data
    }

    // MARK: JavaScript

    /// `player\/05692067\/www-widgetapi…` → `05692067`.
    static func playerID(inIframeAPI script: String) -> String? {
        script.firstMatch(of: /player\\?\/([0-9a-f]{8})\\?\//).map { String($0.1) }
    }

    static func signatureTimestamp(in script: String) -> Int? {
        script.firstMatch(of: /(?:signatureTimestamp|sts)\s*:\s*([0-9]{5,8})/).flatMap { Int($0.1) }
    }

    /// The cache file: the STS on the first line, the preprocessed player after it.
    static func splitCache(_ text: String) -> (Int, String)? {
        guard let newline = text.firstIndex(of: "\n"), let sts = Int(text[..<newline]) else { return nil }
        return (sts, String(text[text.index(after: newline)...]))
    }

    /// Run EJS on the player script; its output is the preprocessed player.
    /// ponytail: blocks a pool thread for the ~3 s this takes, once per player version.
    static func preprocess(_ player: String) throws -> String {
        guard let lib = resource("yt.solver.lib.min"), let core = resource("yt.solver.core.min") else {
            throw failure("solver scripts missing from the bundle")
        }
        let context = JSContext()!
        context.evaluateScript(lib)
        // EJS's core asks for meriyah and astring with `require`, and lib uses structuredClone;
        // JavaScriptCore has neither.
        context.evaluateScript("""
            function require(name) {
                const found = (lib?.lib ?? lib)[name];
                if (!found) { throw `Missing library: ${name}`; }
                return found;
            }
            if (typeof structuredClone !== "function") {
                globalThis.structuredClone = (value) => JSON.parse(JSON.stringify(value));
            }
            """)
        context.evaluateScript(core)
        let input: [String: Any] = ["type": "player", "player": player, "output_preprocessed": true, "requests": []]
        let output = context.objectForKeyedSubscript("jsc")?.objectForKeyedSubscript("default")?
            .call(withArguments: [input])
        if let error = context.exception { throw failure("EJS: \(error)") }
        guard let code = output?.objectForKeyedSubscript("preprocessed_player")?.toString(), !code.isEmpty,
              code != "undefined" else { throw failure("EJS gave no preprocessed player") }
        return code
    }

    /// A context holding `_result = {n, sig}`, filled by the preprocessed player as EJS does.
    static func solvers(_ code: String) throws -> JSContext {
        let context = JSContext()!
        context.setObject(code, forKeyedSubscript: "_code" as NSString)
        context.evaluateScript("var _result = {n: null, sig: null}; Function('_result', _code)(_result);")
        if let error = context.exception { throw failure("preprocessed player: \(error)") }
        return context
    }

    /// YTMKit's resources: in the app's Contents/Resources, where package.sh puts them, else wherever
    /// SwiftPM's `Bundle.module` finds them (`swift run`, tests). Not `Bundle.module` alone: Swift 6.2's
    /// looks only beside the app and in the build folder of the Mac that built it, so a release built
    /// on CI crashed on every other Mac.
    static let resources = Bundle.main.resourceURL
        .flatMap { Bundle(url: $0.appendingPathComponent("Neiro_YTMKit.bundle")) } ?? .module

    static func resource(_ name: String) -> String? {
        guard let url = resources.url(forResource: name, withExtension: "js", subdirectory: "ejs") else {
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    static func failure(_ what: String) -> YTMError { .badResponse("challenge solver: \(what)") }
}

// MARK: - Challenged URLs

/// A web format's stream URL and the challenges on it: `n` in its query (replaced by the
/// answer) and, for a ciphered format, `s` (answered into the `sp` parameter, `sig` by default).
struct ChallengedURL: Sendable {
    var url: URLComponents
    var n: String?
    var sig: String?
    var sigParam = "sig"

    init?(format: JSON) {
        var raw = format["url"].string
        if let cipher = format["signatureCipher"].string {
            let items = URLComponents(string: "?" + cipher)?.queryItems ?? []
            func item(_ name: String) -> String? { items.first { $0.name == name }?.value }
            raw = item("url")
            sig = item("s")
            sigParam = item("sp") ?? "sig"
        }
        guard let raw, let url = URLComponents(string: raw) else { return nil }
        self.url = url
        n = url.queryItems?.first { $0.name == "n" }?.value
    }

    /// The playable URL, given the answers by challenge.
    func solved(_ answers: [String: String]) -> URL? {
        var url = self.url
        var items = url.percentEncodedQueryItems ?? []
        if let n {
            guard let answer = answers[n] else { return nil }
            items = items.map { $0.name == "n" ? URLQueryItem(name: "n", value: Self.encode(answer)) : $0 }
        }
        if let sig {
            guard let answer = answers[sig] else { return nil }
            items.append(URLQueryItem(name: sigParam, value: Self.encode(answer)))
        }
        url.percentEncodedQueryItems = items
        return url.url
    }

    private static func encode(_ value: String) -> String {
        let unreserved = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_.~"))
        return value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
    }
}
