import Foundation

/// The newest published Neiro on GitHub, with the notes of every recent release so the update window
/// can show all of them since the installed version.
struct AppRelease: Sendable, Equatable {
    let version: String   // "0.2.0": the tag without its "v"
    let url: URL          // the release page
    /// Recent published releases' notes, newest first.
    var notes: [ReleaseNotes] = []

    /// GitHub "owner/repo" hosting Neiro's releases. Nil disables remote checks until configured.
    // TODO: Set to your GitHub "owner/repo" once releases are published.
    static let repository: String? = nil

    /// The list, not `releases/latest`: one request brings the notes for every version since this one.
    private static var releasesURL: URL? {
        repository.flatMap { URL(string: "https://api.github.com/repos/\($0)/releases?per_page=20") }
    }

    /// What's new since `current`: the notes of every newer version, newest first.
    func notes(since current: String) -> [ReleaseNotes] {
        notes.filter { Self.isNewer($0.version, than: current) }
    }

    /// Numeric and component-wise ("0.10.0" > "0.9.0", "1.0" == "1.0.0"); a leading "v" is ignored.
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = components(candidate), b = components(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private static func components(_ version: String) -> [Int] {
        var s = Substring(version)
        if s.first == "v" || s.first == "V" { s = s.dropFirst() }
        return s.split(separator: ".").map { Int($0.prefix(while: \.isNumber)) ?? 0 }
    }

    @concurrent static func fetchLatest() async throws -> AppRelease? {
        guard let releasesURL else { return nil }
        var request = URLRequest(url: releasesURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try latest(from: data)
    }

    /// The newest published release (no drafts, no pre-releases) in a releases list, with every
    /// published release's notes; nil when there's none yet.
    static func latest(from data: Data) throws -> AppRelease? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        let published = try decoder.decode([GitHubRelease].self, from: data)
            .filter { !$0.draft && !$0.prerelease }
            .sorted { isNewer($0.version, than: $1.version) }
        guard let newest = published.first else { return nil }
        return AppRelease(
            version: newest.version, url: newest.htmlUrl,
            notes: published.map { ReleaseNotes.parse(version: $0.version, date: $0.publishedAt, body: $0.body ?? "") }
        )
    }

    private struct GitHubRelease: Decodable {   // tag_name, html_url, published_at
        let tagName: String
        let htmlUrl: URL
        let body: String?
        let publishedAt: Date?
        let draft: Bool
        let prerelease: Bool

        var version: String { tagName.hasPrefix("v") ? String(tagName.dropFirst()) : tagName }
    }
}
