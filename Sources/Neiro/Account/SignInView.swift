import SwiftUI
import WebKit

/// Google sign-in, in a web view inside Neiro. Once the page lands on music.youtube.com signed in,
/// it hands back that site's cookies as one `Cookie` header.
struct SignInView: View {
    let onSignedIn: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var done = false

    static let start = URL(string:
        "https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F")!
    /// WebKit's own user agent has no "Version/… Safari/…", so Google and YouTube Music treat it as an
    /// unknown browser. Say it's Safari, which is the engine it is.
    static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) "
        + "Version/26.0 Safari/605.1.15"

    var body: some View {
        VStack(spacing: 0) {
            SignInWebView(start: Self.start, userAgent: Self.userAgent, onLoad: finishIfSignedIn)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack {
                Text("Neiro keeps each account’s session locally on this Mac only.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(12)
        }
        .frame(width: 480, height: 700)
    }

    private func finishIfSignedIn(_ web: WKWebView) {
        guard !done, web.url?.host == "music.youtube.com" else { return }
        Task {
            let now = Date()
            let matching = await web.configuration.websiteDataStore.httpCookieStore.allCookies()
                .filter { cookie in
                    Self.applies(cookie.domain, to: "music.youtube.com")
                        && !cookie.value.isEmpty
                        && cookie.expiresDate.map { $0 > now } != false
                }
            var seen: [String: Int] = [:]
            var cookies: [HTTPCookie] = []
            for cookie in matching {
                if let index = seen[cookie.name] {
                    cookies[index] = cookie
                } else {
                    seen[cookie.name] = cookies.count
                    cookies.append(cookie)
                }
            }
            let authCookies: Set<String> = ["SAPISID", "__Secure-1PAPISID", "__Secure-3PAPISID"]
            let sessionCookies: Set<String> = ["SID", "__Secure-1PSID", "__Secure-3PSID", "LOGIN_INFO"]
            // Landing there signed out also gets here; only a signed-in session has both APISID and SID cookies.
            guard !done,
                  cookies.contains(where: { authCookies.contains($0.name) }),
                  cookies.contains(where: { sessionCookies.contains($0.name) }) else { return }
            done = true
            onSignedIn(cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; "))
            dismiss()
        }
    }

    /// Whether a cookie set for `domain` (".youtube.com", "music.youtube.com") is sent to `host`.
    static func applies(_ domain: String, to host: String) -> Bool {
        let domain = domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        return !domain.isEmpty && (host == domain || host.hasSuffix("." + domain))
    }
}
