import Foundation
import YTMKit

/// Handles both custom `neiro://` deep links (from Widgets, Live Activities, Control Center, Shortcuts)
/// and shared YouTube / YouTube Music URLs (`music.youtube.com`, `youtube.com`, `youtu.be`).
@MainActor
enum NeiroLinkHandler {
    @discardableResult
    static func handle(
        url: URL,
        ytm: YTMClient,
        player: PlayerEngine,
        coordinator: AppCoordinator
    ) async -> Bool {
        if url.scheme?.lowercased() == "neiro" {
            return await handleAppScheme(url, ytm: ytm, player: player, coordinator: coordinator)
        }
        if let link = YouTubeLink(url.absoluteString) {
            return await openYouTubeLink(link, ytm: ytm, player: player, coordinator: coordinator)
        }
        return false
    }

    @discardableResult
    static func openText(
        _ raw: String,
        ytm: YTMClient,
        player: PlayerEngine,
        coordinator: AppCoordinator
    ) async throws -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: trimmed), url.scheme?.lowercased() == "neiro" {
            return await handleAppScheme(url, ytm: ytm, player: player, coordinator: coordinator)
        }
        guard let link = YouTubeLink(trimmed) else { return false }
        let target = try await ytm.open(link)
        apply(target: target, player: player, coordinator: coordinator)
        return true
    }

    private static func handleAppScheme(
        _ url: URL,
        ytm: YTMClient,
        player: PlayerEngine,
        coordinator: AppCoordinator
    ) async -> Bool {
        let host = (url.host() ?? url.pathComponents.dropFirst().first ?? "").lowercased()
        switch host {
        case "nowplaying", "player":
            if player.current != nil {
                coordinator.showNowPlaying = true
            }
            return true
        case "playpause", "toggle":
            player.togglePlayPause()
            return true
        case "next":
            player.next()
            return true
        case "previous", "prev":
            player.previous()
            return true
        case "liked":
            coordinator.selectedTab = .library
            coordinator.navigate(to: .likedSongs)
            return true
        case "downloads", "offline":
            coordinator.selectedTab = .library
            coordinator.navigate(to: .downloads)
            return true
        case "history":
            coordinator.selectedTab = .library
            coordinator.navigate(to: .history)
            return true
        case "search":
            coordinator.showNowPlaying = false
            coordinator.selectedTab = .search
            return true
        case "open":
            if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let encoded = comps.queryItems?.first(where: { $0.name == "url" })?.value,
               let link = YouTubeLink(encoded) {
                return await openYouTubeLink(link, ytm: ytm, player: player, coordinator: coordinator)
            }
            return false
        default:
            return false
        }
    }

    @discardableResult
    private static func openYouTubeLink(
        _ link: YouTubeLink,
        ytm: YTMClient,
        player: PlayerEngine,
        coordinator: AppCoordinator
    ) async -> Bool {
        guard let target = try? await ytm.open(link) else { return false }
        apply(target: target, player: player, coordinator: coordinator)
        return true
    }

    private static func apply(
        target: LinkTarget,
        player: PlayerEngine,
        coordinator: AppCoordinator
    ) {
        switch target.item {
        case .track(let track):
            if !target.queue.isEmpty,
               let idx = target.queue.firstIndex(where: { $0.videoID == track.videoID }) {
                player.play(target.queue, startingAt: idx)
            } else if !target.queue.isEmpty {
                player.play(target.queue, startingAt: 0)
            } else {
                player.play(track)
            }
            if let start = target.start, start > 0 {
                let targetID = track.videoID
                Task {
                    try? await Task.sleep(for: .milliseconds(700))
                    if player.current?.videoID == targetID {
                        player.seek(to: TimeInterval(start))
                    }
                }
            }
            coordinator.showNowPlaying = true
        case .album(let album):
            coordinator.navigate(to: .collection(browseID: album.browseID, title: album.title))
        case .playlist(let playlist):
            coordinator.navigate(to: .collection(browseID: playlist.browseID, title: playlist.title))
        case .artist(let artist):
            coordinator.navigate(to: .artist(browseID: artist.browseID, name: artist.name))
        case .button(let button):
            coordinator.navigate(to: .browse(browseID: button.browseID, params: button.params, title: button.title))
        }
    }
}
