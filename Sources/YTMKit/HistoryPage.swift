import Foundation

/// One of History's groups ("Today", "Last week", "November 2026"): the songs played then,
/// most recent first.
public struct HistorySection: Sendable, Hashable, Identifiable {
    /// Given when the page is read, so two alike groups stay two.
    public let id = UUID()
    public let title: String
    public var items: [HistoryItem]
}

/// A song in History, with what takes it out again.
public struct HistoryItem: Sendable, Hashable, Identifiable {
    public var id: String { feedbackToken ?? track.videoID }
    public let track: Track
    /// What `removeFromHistory(_:)` takes; nil when the row has no "Remove from history".
    public let feedbackToken: String?
}

extension Pages {
    /// History (`browse` FEmusic_history): a `musicShelfRenderer` per group. It comes whole,
    /// with no continuation.
    static func history(_ v: JSON) -> [HistorySection] {
        let tab = v["contents"]["singleColumnBrowseResultsRenderer"]["tabs"][0]["tabRenderer"]
        return tab["content"]["sectionListRenderer"]["contents"].array.compactMap { section in
            let shelf = section["musicShelfRenderer"]
            let items = shelf["contents"].array.compactMap { row -> HistoryItem? in
                guard case .track(let track)? = item(row, labelled: false) else { return nil }
                return HistoryItem(track: track, feedbackToken: removalToken(row["musicResponsiveListItemRenderer"]))
            }
            return items.isEmpty ? nil : HistorySection(title: text(shelf["title"]) ?? "", items: items)
        }
    }

    /// A row's "Remove from history" token, found by its icon: the label is in the account's language.
    static func removalToken(_ row: JSON) -> String? {
        let remove = row["menu"]["menuRenderer"]["items"].array.lazy.map { $0["menuServiceItemRenderer"] }
            .first { $0["icon"]["iconType"].string == "REMOVE_FROM_HISTORY" }
        return remove?["serviceEndpoint"]["feedbackEndpoint"]["feedbackToken"].string
    }
}

extension YTMClient {
    /// The signed-in account's History: what it played lately, by day, week and month.
    public func history() async throws -> [HistorySection] {
        guard auth != nil else { throw YTMError.signedOut }
        return Pages.history(try await call("browse", ["browseId": "FEmusic_history"]))
    }

    /// Takes a song out of History, by its `HistoryItem.feedbackToken`.
    public func removeFromHistory(_ feedbackToken: String) async throws {
        guard auth != nil else { throw YTMError.signedOut }
        let answer = try await call("feedback", ["feedbackTokens": [.string(feedbackToken)]])
        if answer["feedbackResponses"].array.contains(where: { $0["isProcessed"].bool == false }) {
            throw YTMError.badResponse("History didn't take the song out")
        }
    }
}
