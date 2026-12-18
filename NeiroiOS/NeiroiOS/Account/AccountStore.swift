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
    @ObservationIgnored private var sessionGeneration = 0
    @ObservationIgnored private var activationTask: Task<Void, Never>?
    @ObservationIgnored private var pendingRatings: [String: Bool] = [:]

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
        info = nil
        likedVideoIDs = []
        editablePlaylists = []
        activePageID = pageID
        UserDefaults.standard.set(pageID, forKey: Self.pageIDKey)
        await activate(cookies: cookies, pageID: pageID, persist: false)
    }

    func signOut() async {
        sessionGeneration += 1
        activationTask?.cancel()
        activationTask = nil
        pendingRatings = [:]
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
        activationTask?.cancel()
        sessionGeneration += 1
        let gen = sessionGeneration
        pendingRatings = [:]
        if persist {
            KeychainStore.set(cookies, for: Self.cookiesKey)
            UserDefaults.standard.set(pageID, forKey: Self.pageIDKey)
        }
        let ytSession = YouTubeSession(cookies: cookies, pageID: pageID) { [weak self] updated in
            Task { @MainActor in
                guard let self, self.sessionGeneration == gen, self.isSignedIn else { return }
                KeychainStore.set(updated, for: Self.cookiesKey)
            }
        }
        session = ytSession
        activePageID = pageID
        await ytm.setAuth(ytSession)
        guard sessionGeneration == gen else { return }
        await ytSession.startRotating()
        guard sessionGeneration == gen else { return }
        isSignedIn = true
        sessionVersion += 1

        let task = Task { [weak self] in
            guard let self else { return }
            do {
                async let accountTask = ytm.account()
                async let listTask = try? ytm.accountList()
                let fetchedInfo = try await accountTask
                guard !Task.isCancelled, self.sessionGeneration == gen, self.session === ytSession else { return }
                info = fetchedInfo
                channels = (await listTask)?.channels ?? []
                guard !Task.isCancelled, self.sessionGeneration == gen, self.session === ytSession else { return }
                lastError = nil
                await refreshLibraryMetadata()
            } catch YTMError.signedOut {
                if !Task.isCancelled, self.sessionGeneration == gen {
                    await signOut()
                }
            } catch {
                if !Task.isCancelled, self.sessionGeneration == gen {
                    lastError = error.localizedDescription
                }
            }
        }
        activationTask = task
        await task.value
    }

    func refreshLibraryMetadata() async {
        guard isSignedIn else { return }
        let gen = sessionGeneration
        async let likes = try? ytm.likedSongs()
        async let playlists = try? ytm.playlists()
        let fetchedLikes = await likes
        let fetchedPlaylists = await playlists
        guard sessionGeneration == gen, isSignedIn else { return }
        if let tracks = fetchedLikes {
            var updated = Set(tracks.map(\.videoID))
            for (videoID, wantedLiked) in pendingRatings {
                if wantedLiked { updated.insert(videoID) } else { updated.remove(videoID) }
            }
            likedVideoIDs = updated
        }
        if let lists = fetchedPlaylists {
            editablePlaylists = lists.filter(\.isEditable)
        }
    }

    func isLiked(_ videoID: String) -> Bool {
        likedVideoIDs.contains(videoID)
    }

    func toggleLike(videoID: String) async {
        guard isSignedIn else { return }
        let gen = sessionGeneration
        let wasLiked = likedVideoIDs.contains(videoID)
        let targetLiked = !wasLiked
        pendingRatings[videoID] = targetLiked
        if targetLiked {
            likedVideoIDs.insert(videoID)
        } else {
            likedVideoIDs.remove(videoID)
        }
        do {
            try await ytm.rate(videoID, targetLiked ? .like : .indifferent)
            if sessionGeneration == gen, pendingRatings[videoID] == targetLiked {
                pendingRatings[videoID] = nil
            }
        } catch {
            // Roll back on failure only if still in the same session and no newer toggle superseded this one.
            if sessionGeneration == gen, isSignedIn, pendingRatings[videoID] == targetLiked {
                pendingRatings[videoID] = nil
                if wasLiked {
                    likedVideoIDs.insert(videoID)
                } else {
                    likedVideoIDs.remove(videoID)
                }
            }
            if sessionGeneration == gen {
                lastError = error.localizedDescription
            }
        }
    }

    func setRating(_ rating: Rating, videoID: String) async {
        guard isSignedIn else { return }
        let gen = sessionGeneration
        let previous = likedVideoIDs.contains(videoID)
        let targetLiked = rating == .like
        pendingRatings[videoID] = targetLiked
        if targetLiked {
            likedVideoIDs.insert(videoID)
        } else {
            likedVideoIDs.remove(videoID)
        }
        do {
            try await ytm.rate(videoID, rating)
            if sessionGeneration == gen, pendingRatings[videoID] == targetLiked {
                pendingRatings[videoID] = nil
            }
        } catch {
            if sessionGeneration == gen, isSignedIn, pendingRatings[videoID] == targetLiked {
                pendingRatings[videoID] = nil
                if previous { likedVideoIDs.insert(videoID) } else { likedVideoIDs.remove(videoID) }
            }
        }
    }

    func createPlaylist(title: String, description: String = "", privacy: PlaylistPrivacy = .private,
                        videoIDs: [String] = []) async throws -> String {
        let id = try await ytm.createPlaylist(title: title, description: description, privacy: privacy, videoIDs: videoIDs)
        await refreshLibraryMetadata()
        return id
    }
}
