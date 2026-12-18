import SwiftUI
import WebKit

/// Google / YouTube Music sign-in sheet using a non-persistent `WKWebView` cookie store so cookie
/// rotation in `YouTubeSession` never collides with a stale browser copy.
struct SignInSheet: View {
    let onSignedIn: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var finished = false
    @State private var isLoading = true

    static let startURL = URL(
        string: "https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F"
    )!

    static let mobileSafariUA =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 "
        + "(KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1"

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                SignInWebView(
                    url: Self.startURL,
                    userAgent: Self.mobileSafariUA,
                    isLoading: $isLoading,
                    onLoad: finishIfSignedIn
                )
                .ignoresSafeArea(edges: .bottom)

                if isLoading {
                    ProgressView()
                        .progressViewStyle(.linear)
                }
            }
            .navigationTitle("Sign in to YouTube Music")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func finishIfSignedIn(_ webView: WKWebView) {
        guard !finished, webView.url?.host == "music.youtube.com" else { return }
        Task {
            let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
                .filter { Self.applies($0.domain, to: "music.youtube.com") }
            guard !finished, cookies.contains(where: { $0.name == "SAPISID" }) else { return }
            finished = true
            let header = cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
            onSignedIn(header)
            dismiss()
        }
    }

    static func applies(_ domain: String, to host: String) -> Bool {
        let cleaned = domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        return !cleaned.isEmpty && (host == cleaned || host.hasSuffix("." + cleaned))
    }
}

private struct SignInWebView: UIViewRepresentable {
    let url: URL
    let userAgent: String
    @Binding var isLoading: Bool
    let onLoad: (WKWebView) -> Void

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = userAgent
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onLoad = onLoad
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(isLoading: $isLoading, onLoad: onLoad)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        @Binding var isLoading: Bool
        var onLoad: (WKWebView) -> Void

        init(isLoading: Binding<Bool>, onLoad: @escaping (WKWebView) -> Void) {
            self._isLoading = isLoading
            self.onLoad = onLoad
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            isLoading = true
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoading = false
            onLoad(webView)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
            isLoading = false
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: any Error
        ) {
            isLoading = false
        }
    }
}
