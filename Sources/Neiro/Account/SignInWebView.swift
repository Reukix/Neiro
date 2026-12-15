import SwiftUI
import WebKit

/// Sign-in's web view, which calls `onLoad` each time a page finishes loading. Its cookie store is
/// non-persistent: Neiro keeps the only copy of the session, so cookie rotation never leaves a stale
/// twin behind for Google to flag as stolen.
struct SignInWebView: NSViewRepresentable {
    let start: URL
    let userAgent: String
    let onLoad: (WKWebView) -> Void

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.customUserAgent = userAgent
        web.navigationDelegate = context.coordinator
        web.load(URLRequest(url: start))
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        context.coordinator.onLoad = onLoad
    }

    func makeCoordinator() -> Loads { Loads(onLoad: onLoad) }

    final class Loads: NSObject, WKNavigationDelegate {
        var onLoad: (WKWebView) -> Void

        init(onLoad: @escaping (WKWebView) -> Void) { self.onLoad = onLoad }

        func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) { onLoad(web) }
    }
}
