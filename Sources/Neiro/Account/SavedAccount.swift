import Foundation
import YTMKit

/// A Google account signed in on this Mac, as the account menu and Settings › Accounts list it. Its session (the
/// cookies) is the Keychain item `key`, never here.
struct SavedAccount: Codable, Hashable, Identifiable {
    /// "" for the session Neiro saved before it took several accounts: it keeps its Keychain item.
    let id: String
    var name = ""
    var handle: String?
    var photo: URL?
    var isPremium: Bool?
    /// Google's ID for it, the same on every sign-in: how a second sign-in to it is told from a namesake.
    var googleID: String?
    /// The brand channels it manages, as YouTube Music's account switcher last listed them.
    var channels: [BrandChannel] = []

    var key: String { id.isEmpty ? "youtube-cookies" : "youtube-cookies-\(id)" }
    /// Its name, or a stand-in until YouTube has said it (a new sign-in, or the first launch after the update offline).
    var displayName: String { name.isEmpty ? String(localized: "Your account") : name }
}

extension SavedAccount {
    /// What says who it is: the diagnostic log never keeps it.
    var secrets: [String] {
        [id, name, googleID, handle, handle.map { String($0.trimmingPrefix("@")) }].compactMap(\.self)
            + channels.flatMap { [$0.pageID, $0.name, $0.handle].compactMap(\.self) }
    }
}

/// Whom requests go as: one of the saved accounts, as itself or as one of its brand channels.
struct Identity: Codable, Hashable {
    let account: String
    var pageID: String?
}
