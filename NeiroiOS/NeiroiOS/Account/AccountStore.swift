import Foundation
import Observation
import YTMKit

/// Signed-in Google / YouTube Music account state, liked song tracking, and playlist management.
@MainActor @Observable
final class AccountStore {
    nonisolated private static let cookiesKey = "ytm.session.cookies"
    private static let pageIDKey = "ytm.session.pageID"

    let ytm: YTMClient

    private(set) var isSignedIn = false
    private(set) var sessionVersion = 0
    private(set) var info: AccountInfo?
    private(set) var channels: [BrandChannel] = []
    private(set) var activePageID: String?
    private(set) var isRestoring = false
    private(set) var likedVideoIDs: Set<String> = []
    private(set) var editablePlaylists: [PlaylistCard] = []
    private(set) var lastError: String?

    @ObservationIgnored private var session: YouTubeSession?

    init(ytm: YTMClient) {
        self.ytm = ytm
        self.activePageID = UserDefaults.standard.string(forKey: Self.pageIDKey)
    }

    func restoreIfAvailable() async {
        guard session == nil, let cookies = KeychainStore.string(for: Self.cookiesKey), !cookies.isEmpty else {
            return
        }
        isRestoring = true
        defer { isRestoring = false }
        await activate(cookies: cookies, pageID: activePageID, persist: false)
    }

    func signIn(cookies: String) async {
        lastError = nil
        await activate(cookies: cookies, pageID: nil, persist: true)
    }

    func switchChannel(pageID: String?) async {
        guard let cookies = KeychainStore.string(for: Self.cookiesKey), !cookies.isEmpty else { return }
        activePageID = pageID
        UserDefaults.standard.set(pageID, forKey: Self.pageIDKey)
        await activate(cookies: cookies, pageID: pageID, persist: false)
    }

    func signOut() async {
        session = nil
        info = nil
        channels = []
        activePageID = nil
        likedVideoIDs = []
        editablePlaylists = []
        lastError = nil
        KeychainStore.set(nil, for: Self.cookiesKey)
        UserDefaults.standard.removeObject(forKey: Self.pageIDKey)
        await ytm.setAuth(nil)
        isSignedIn = false
        sessionVersion += 1
    }

    private func activate(cookies: String, pageID: String?, persist: Bool) async {
        if persist {
            KeychainStore.set(cookies, for: Self.cookiesKey)
            UserDefaults.standard.set(pageID, forKey: Self.pageIDKey)
        }
        let ytSession = YouTubeSession(cookies: cookies, pageID: pageID) { updated in
            KeychainStore.set(updated, for: Self.cookiesKey)
        }
        session = ytSession
        activePageID = pageID
        await ytm.setAuth(ytSession)
        await ytSession.startRotating()
        isSignedIn = true
        sessionVersion += 1

        do {
            async let accountTask = ytm.account()
            async let listTask = try? ytm.accountList()
            let fetchedInfo = try await accountTask
            info = fetchedInfo
            channels = (await listTask)?.channels ?? []
            lastError = nil
            await refreshLibraryMetadata()
        } catch YTMError.signedOut {
            await signOut()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func refreshLibraryMetadata() async {
        guard isSignedIn else { return }
        async let likes = try? ytm.likedSongs()
        async let playlists = try? ytm.playlists()
        if let tracks = await likes {
            likedVideoIDs = Set(tracks.map(\.videoID))
        }
        if let lists = await playlists {
            editablePlaylists = lists.filter(\.isEditable)
        }
    }

    func isLiked(_ videoID: String) -> Bool {
        likedVideoIDs.contains(videoID)
    }

    func toggleLike(videoID: String) async {
        guard isSignedIn else { return }
        let wasLiked = likedVideoIDs.contains(videoID)
        if wasLiked {
            likedVideoIDs.remove(videoID)
        } else {
            likedVideoIDs.insert(videoID)
        }
        do {
            try await ytm.rate(videoID, wasLiked ? .indifferent : .like)
        } catch {
            // Roll back on failure.
            if wasLiked {
                likedVideoIDs.insert(videoID)
            } else {
                likedVideoIDs.remove(videoID)
            }
            lastError = error.localizedDescription
        }
    }

    func setRating(_ rating: Rating, videoID: String) async {
        guard isSignedIn else { return }
        let previous = likedVideoIDs.contains(videoID)
        if rating == .like {
            likedVideoIDs.insert(videoID)
        } else {
            likedVideoIDs.remove(videoID)
        }
        do {
            try await ytm.rate(videoID, rating)
        } catch {
            if previous { likedVideoIDs.insert(videoID) } else { likedVideoIDs.remove(videoID) }
        }
    }

    func createPlaylist(title: String, description: String = "", privacy: PlaylistPrivacy = .private,
                        videoIDs: [String] = []) async throws -> String {
        let id = try await ytm.createPlaylist(title: title, description: description, privacy: privacy, videoIDs: videoIDs)
        await refreshLibraryMetadata()
        return id
    }
}
