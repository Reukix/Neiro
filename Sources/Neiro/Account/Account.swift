import CryptoKit
import SwiftUI
import YTMKit

/// The YouTube accounts signed in on this Mac, and the one requests go as. Each account's session (its cookies) is
/// its own Keychain item, and every change (Set-Cookie, rotation) is written back, so the saved copy never goes stale.
@MainActor @Observable
final class Account {
    /// Who's signed in, as `identity`: the account's own or one of its brand channels.
    private(set) var info: AccountInfo?
    /// Every Google account signed in on this Mac, in the order they were added.
    private(set) var accounts: [SavedAccount] = Account.stored([SavedAccount].self, "accounts") ?? [] {
        didSet {
            Self.store(accounts, "accounts")
            DiagnosticLog.shared.setSecrets(accounts.flatMap(\.secrets))
        }
    }
    /// Whom requests go as, and whose library the window shows; nil signed out.
    private(set) var identity: Identity? {
        didSet { Self.store(identity, "identity") }
    }
    var isSignedIn: Bool { identity != nil }
    /// The account `identity` is, or is a channel of.
    var current: SavedAccount? { accounts.first { $0.id == identity?.account } }
    var problem: String?
    /// The problem is a session that ended: its alert offers Sign In….
    private(set) var sessionEnded = false
    /// Liked Music, newest first; nil until it has loaded.
    private(set) var liked: [Track]?
    /// Which songs are liked, for every like button; changes at once, before YouTube answers.
    private(set) var likedIDs: Set<String> = []
    /// The sidebar's playlists, as YouTube Music lists them; Liked Music aside (that's Liked Songs).
    private(set) var playlists: [PlaylistCard] = []
    /// Signing in, the library still on its way: the sidebar shimmers where the playlists go.
    private(set) var isLoadingLibrary = false
    /// Restricted Mode as requests carry it (Settings › Account): Home reloads on it, as on signing in.
    private(set) var restrictedMode = UserDefaults.standard.bool(forKey: "restrictedMode")

    /// Keychain writes, in order and off the main thread and the request path: a write can wait on
    /// macOS asking whether Neiro may use its own item, and nothing else should wait with it.
    nonisolated private static let saving = DispatchQueue(label: "neiro.keychain", qos: .utility)

    nonisolated private static func save(_ cookies: String?, as key: String) {
        saving.async { Keychain.set(cookies, for: key) }
    }
    @ObservationIgnored private var session: YouTubeSession?
    /// Switching to an account: a newer switch cancels it, so the old account's library never lands on the new one.
    @ObservationIgnored private var activation: Task<Void, Never>?

    @ObservationIgnored private var restored = false
    /// The saved session has been tried; until then, signed out may only mean "not yet".
    private(set) var hasRestored = false
    /// The search field's Recent, this account's.
    let searches = RecentSearches()
    /// Save to Playlist: its Recent, which playlists hold a song, the banner after a change.
    @ObservationIgnored private(set) lazy var saver = PlaylistSaver(account: self)

    init() { DiagnosticLog.shared.setSecrets(accounts.flatMap(\.secrets)) }

    /// Signs back in as whoever was in use. Off the main thread: a Keychain read can wait on macOS's "allow access"
    /// dialog (every rebuild while ad-hoc signed), and the UI mustn't.
    func restore() async {
        guard !restored else { return }
        restored = true
        // The one session Neiro kept before it took several accounts becomes the first.
        var first: String?
        if accounts.isEmpty, let cookies = await Self.cookies(for: SavedAccount(id: "").key) {
            accounts = [SavedAccount(id: "")]
            first = cookies
        }
        if let saved = Self.stored(Identity.self, "identity"), accounts.contains(where: { $0.id == saved.account }) {
            await use(saved, cookies: first)
        } else if let account = accounts.first {
            await use(Identity(account: account.id), cookies: first)
        }
        hasRestored = true
    }

    /// This build's own sessions only: the dev build signs in on its own. A copy of the released app's session
    /// ended within hours, most likely as the two apps each refreshed one Google session's cookies.
    @concurrent nonisolated private static func cookies(for key: String) async -> String? { Keychain.string(for: key) }

    /// A new account, from the sign-in sheet: it's the one in use after it. Signing in again to an account that's
    /// already here replaces it.
    func signIn(cookies: String) async {
        let added = SavedAccount(id: UUID().uuidString)
        Self.save(cookies, as: added.key)
        accounts.append(added)
        await use(Identity(account: added.id), cookies: cookies)
    }

    /// Requests go as `identity` from now on: the song plays on, and the library, likes and Home load as its.
    func use(_ identity: Identity, cookies: String? = nil) async {
        activation?.cancel()
        let switching = Task { await activate(identity, cookies: cookies) }
        activation = switching
        await switching.value
    }

    private func activate(_ identity: Identity, cookies given: String?) async {
        guard let saved = accounts.first(where: { $0.id == identity.account }) else { return }
        problem = nil
        var cookies = given
        if cookies == nil { cookies = await Self.cookies(for: saved.key) }
        guard let cookies else { return await ended(saved) }
        guard !Task.isCancelled else { return }
        let key = saved.key
        let savedID = saved.id
        let session = YouTubeSession(cookies: cookies, pageID: identity.pageID) { [weak self] updated in
            Task { @MainActor in
                guard let self, self.accounts.contains(where: { $0.id == savedID }) else { return }
                Account.save(updated, as: key)
            }
        }
        self.session = session
        forgetLibrary()
        await ytm.setAuth(session)
        await session.startRotating()
        guard !Task.isCancelled else { return }   // a newer switch is under way: it sets whose identity this is
        self.identity = identity
        isLoadingLibrary = true
        defer { if self.session === session { isLoadingLibrary = false } }
        do {
            let info = try await ytm.account()
            guard !Task.isCancelled else { return }
            self.info = info
            if identity.pageID == nil { remember(info, as: saved.id) }
            async let list = try? ytm.accountList()
            async let loadingPlaylists: Void = retrying("load playlists") { try await self.loadPlaylists() }
            await retrying("load Liked Songs") { try await self.loadLiked() }   // like buttons show unliked until then
            await loadingPlaylists
            let listed = await list
            guard !Task.isCancelled, let index = accounts.firstIndex(where: { $0.id == saved.id }) else { return }
            if let listed {
                accounts[index].channels = listed.channels
                accounts[index].googleID = listed.accountID ?? accounts[index].googleID
            }
            forgetTwins(of: accounts[index])
        } catch YTMError.signedOut {
            if !Task.isCancelled { await ended(saved) }
        } catch {
            if !Task.isCancelled { problem = error.localizedDescription }
        }
    }

    /// The account's own name, picture and Premium, for the menu while another is in use.
    private func remember(_ info: AccountInfo, as id: String) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        accounts[index].name = info.name
        accounts[index].handle = info.handle
        accounts[index].photo = info.photo
        accounts[index].isPremium = info.isPremium ?? accounts[index].isPremium
    }

    /// Another entry for the same Google account, signed in to again, goes with its session. The same account is the
    /// same Google ID, or the same channel handle; a name alone isn't, as two accounts can share one.
    private func forgetTwins(of saved: SavedAccount) {
        let twins = accounts.filter { other in
            other.id != saved.id && (saved.googleID != nil && other.googleID == saved.googleID
                || saved.handle != nil && other.handle == saved.handle)
        }
        for twin in twins { Self.save(nil, as: twin.key) }
        accounts.removeAll { twins.contains($0) }
    }

    /// A session Google no longer knows: the account goes, and the alert says so and offers to sign in again.
    private func ended(_ saved: SavedAccount) async {
        await signOut(saved.id)
        problem = saved.name.isEmpty ? "Your YouTube session ended. Sign in again."
            : "Your YouTube session for \(saved.name) ended. Sign in again."
        sessionEnded = true
    }

    /// A library read at sign-in, tried again after `pause` and twice that: YouTube Music now and then answers one
    /// with a 500, and nothing reads the playlists again this launch. Then the alert says why the sidebar is empty.
    func retrying(_ what: String, pause: Duration = .seconds(2), _ read: () async throws -> Void) async {
        for attempt in 1...3 {
            do {
                return try await read()
            } catch {
                if Task.isCancelled { return }
                if attempt == 3 { return fail(what, error) }
                devLog("\(what) failed, trying again: \(error.localizedDescription)")
                try? await Task.sleep(for: pause * attempt)
            }
        }
    }

    /// Restricted Mode on or off for every request from now on; Home reloads once the client has it.
    func setRestrictedMode(_ on: Bool) async {
        await ytm.setRestrictedMode(on)
        if restrictedMode != on { restrictedMode = on }
    }

    /// Reads Liked Music again: on sign-in and whenever Liked Songs opens.
    func loadLiked() async throws {
        let tracks = try await ytm.likedSongs()
        try Task.checkCancellation()   // another account since
        liked = tracks
        likedIDs = Set(tracks.map(\.videoID))
    }

    /// Reads the account's playlists, every page: on sign-in.
    func loadPlaylists() async throws {
        let lists = try await ytm.playlists().filter { $0.browseID != "VLLM" }
        try Task.checkCancellation()   // another account since
        playlists = lists
    }

    /// Renames one of the account's playlists: the sidebar and its page show the new name at once, and the old one
    /// again if YouTube Music says no.
    @discardableResult
    func renamePlaylist(_ browseID: String, to title: String) async -> Bool {
        let activeIdentity = identity
        let previousTitle = playlists.first { $0.browseID == browseID }?.title
        playlists = playlists.map { card in
            card.browseID != browseID ? card : PlaylistCard(browseID: card.browseID, title: title,
                                                            subtitle: card.subtitle, thumbnails: card.thumbnails,
                                                            isEditable: card.isEditable)
        }
        do {
            try await ytm.editPlaylist(browseID, title: title)
            devLog("renamed \(browseID)")
            return true
        } catch {
            if identity == activeIdentity, let previousTitle {
                playlists = playlists.map { card in
                    card.browseID != browseID ? card : PlaylistCard(browseID: card.browseID, title: previousTitle,
                                                                    subtitle: card.subtitle, thumbnails: card.thumbnails,
                                                                    isEditable: card.isEditable)
                }
            }
            fail("rename \(browseID)", error)
            return false
        }
    }

    /// A playlist YouTube Music no longer has (deleted elsewhere): out of the sidebar.
    func forgetPlaylist(_ browseID: String) {
        playlists.removeAll { $0.browseID == browseID }
    }

    /// Deletes one of the account's playlists, on YouTube Music too: it leaves the sidebar once YouTube Music says
    /// it's gone.
    func deletePlaylist(_ browseID: String) async -> Bool {
        do {
            try await ytm.deletePlaylist(browseID)
            playlists.removeAll { $0.browseID == browseID }
            devLog("deleted \(browseID)")
            return true
        } catch {
            fail("delete \(browseID)", error)
            return false
        }
    }

    /// Likes or unlikes a song: the button changes at once, and changes back if YouTube says no.
    func setLiked(_ isLiked: Bool, videoID: String) async {
        await rate(videoID, isLiked ? .like : .indifferent)
    }

    /// Likes, unlikes or dislikes a song. Like buttons change at once, and change back if YouTube says no.
    func rate(_ videoID: String, _ rating: Rating) async {
        let activeIdentity = identity
        let wasLiked = likedIDs.contains(videoID)
        if rating == .like { likedIDs.insert(videoID) } else { likedIDs.remove(videoID) }
        do {
            try await ytm.rate(videoID, rating)
            if identity == activeIdentity, rating != .like { liked?.removeAll { $0.videoID == videoID } }
        } catch {
            if identity == activeIdentity {
                if wasLiked { likedIDs.insert(videoID) } else { likedIDs.remove(videoID) }
            }
            fail("\(rating.rawValue) \(videoID)", error)
        }
    }

    /// Makes a playlist, with songs in it or empty, then reads the playlists again so the sidebar lists it
    /// (first, while YouTube Music doesn't list it yet). Nil, and the alert says why, if YouTube says no.
    func createPlaylist(title: String, description: String, privacy: PlaylistPrivacy,
                        videoIDs: [String] = []) async -> PlaylistCard? {
        do {
            let id = try await ytm.createPlaylist(title: title, description: description, privacy: privacy,
                                                  videoIDs: videoIDs)
            devLog("created playlist \(id) with \(videoIDs.count) songs")
            try? await loadPlaylists()
            if let listed = playlists.first(where: { $0.browseID == "VL" + id }) { return listed }
            let made = PlaylistCard(browseID: "VL" + id, title: title, subtitle: "", thumbnails: [], isEditable: true)
            playlists.insert(made, at: 0)
            return made
        } catch {
            fail("new playlist with \(videoIDs.count) songs", error)
            return nil
        }
    }

    /// A change YouTube didn't make: in the log, and in the account's alert.
    func fail(_ what: String, _ error: any Error) {
        devLog("\(what) failed: \(error.localizedDescription)")
        problem = error.localizedDescription
    }

    /// Whose Recently played shows: a hash of the account's handle (or name), so the database doesn't hold
    /// it; "" signed out; nil until that's known (at launch, or signed in but the account not loaded).
    var recentlyPlayedScope: String? {
        guard isSignedIn else { return hasRestored ? "" : nil }
        guard let info else { return nil }
        return SHA256.hash(data: Data((info.handle ?? info.name).utf8)).prefix(8)
            .map { String(format: "%02x", $0) }.joined()
    }

    /// Signs out of the account in use.
    func signOut() async {
        if let id = identity?.account { await signOut(id) }
    }

    /// Forgets an account and its session on this Mac. The one in use: the next one is, or none and Neiro is signed
    /// out.
    func signOut(_ id: String) async {
        guard let gone = accounts.first(where: { $0.id == id }) else { return }
        Self.save(nil, as: gone.key)
        accounts.removeAll { $0.id == id }
        guard identity?.account == id else { return }
        if let next = accounts.first { return await use(Identity(account: next.id)) }
        activation?.cancel()
        session = nil
        identity = nil
        forgetLibrary()
        await ytm.setAuth(nil)
    }

    /// The account and library shown, before another's load.
    private func forgetLibrary() {
        info = nil
        liked = nil
        likedIDs = []
        playlists = []
        saver.forget()
    }

    nonisolated private static func stored<Value: Decodable>(_: Value.Type, _ key: String) -> Value? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    nonisolated private static func store(_ value: some Encodable, _ key: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key)
    }
}

// Out of the class body, which is at SwiftLint's 250 lines.
extension Account {
    /// For `.alert(isPresented:)`: dismissing the alert clears the problem.
    var showsProblem: Bool {
        get { problem != nil }
        set {
            if !newValue {
                problem = nil
                sessionEnded = false
            }
        }
    }
}
