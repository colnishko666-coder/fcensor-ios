import SwiftUI
import WebKit

/// Вход в Яндекс через OAuth-страницу. Токен забираем из адреса,
/// на который Яндекс перебрасывает после входа.
struct LoginView: View {
    var onToken: (String) -> Void
    var onCancel: () -> Void

    var body: some View {
        NavigationStack {
            AuthWebView(onToken: onToken, onCancel: onCancel)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Вход в Яндекс")
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct AuthWebView: UIViewRepresentable {
    var onToken: (String) -> Void
    var onCancel: () -> Void

    /// Тот же OAuth-клиент, что у клиента Яндекс Музыки.
    static let clientID = "23cabbbdc6cd418abb4b39c32c41195d"
    static let redirectURI = "yandexmusic://auth"

    static var authorizeURL: URL {
        var comps = URLComponents(string: "https://oauth.yandex.ru/authorize")!
        comps.queryItems = [
            .init(name: "response_type", value: "token"),
            .init(name: "client_id", value: clientID),
            .init(name: "redirect_uri", value: redirectURI),
        ]
        return comps.url!
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.allowsBackForwardNavigationGestures = true
        context.coordinator.web = web
        web.load(URLRequest(url: Self.authorizeURL))
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let parent: AuthWebView
        weak var web: WKWebView?
        private var finished = false

        init(_ parent: AuthWebView) { self.parent = parent }

        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard !finished, let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }

            let text = url.absoluteString
            if text.contains("access_token=") || url.scheme == "yandexmusic" {
                if let token = Self.token(from: text) {
                    finished = true
                    decisionHandler(.cancel)
                    parent.onToken(token)
                    return
                }
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // Если редирект перехватить не удалось, пробуем прочитать адрес ещё раз.
            webView.evaluateJavaScript("location.href") { value, _ in
                guard !self.finished, let href = value as? String, href.contains("access_token="),
                      let token = Self.token(from: href) else { return }
                self.finished = true
                self.parent.onToken(token)
            }
        }

        static func token(from text: String) -> String? {
            guard let range = text.range(of: "access_token=") else { return nil }
            let rest = text[range.upperBound...]
            let token = String(rest.prefix { $0 != "&" && $0 != "#" })
            return token.count > 20 ? token : nil
        }
    }
}
