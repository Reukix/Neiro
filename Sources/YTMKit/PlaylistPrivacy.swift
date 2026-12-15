import Foundation

/// Who can see a playlist: `playlist/create`'s `privacyStatus`.
public enum PlaylistPrivacy: String, Sendable, Hashable, CaseIterable {
    case `private` = "PRIVATE"
    case unlisted = "UNLISTED"
    case `public` = "PUBLIC"
}
