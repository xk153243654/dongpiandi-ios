import SwiftUI
import WebKit

/// WKWebView 的 SwiftUI 封装
struct WebContainer: UIViewRepresentable {
    @EnvironmentObject private var app: AppState

    func makeCoordinator() -> Coordinator { Coordinator(app) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.websiteDataStore = .default()          // 登录态持久化
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true

        let prefs = WKWebpagePreferences()
        prefs.allowsContentJavaScript = true
        cfg.defaultWebpagePreferences = prefs

        let web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator
        web.allowsBackForwardNavigationGestures = true
        web.isOpaque = false
        web.backgroundColor = UIColor(Theme.background)
        web.scrollView.backgroundColor = UIColor(Theme.background)
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.customUserAgent = Self.userAgent

        context.coordinator.attach(web)
        web.load(URLRequest(url: AppState.baseURL))
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}

    /// 伪装成 Safari iOS，避免站点走降级页面
    static let userAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) " +
        "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    // MARK: - Coordinator
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private let app: AppState
        private weak var web: WKWebView?
        private var observers: [NSObjectProtocol] = []

        init(_ app: AppState) { self.app = app }

        func attach(_ web: WKWebView) {
            self.web = web
            let nc = NotificationCenter.default

            observers.append(nc.addObserver(forName: .navigateChannel, object: nil, queue: .main) { [weak self] note in
                guard let ch = note.object as? Channel, let web = self?.web else { return }
                self?.app.currentChannel = ch
                var comps = URLComponents(url: AppState.baseURL, resolvingAgainstBaseURL: false)
                comps?.path = ch.path
                if let url = comps?.url { web.load(URLRequest(url: url)) }
            })
            observers.append(nc.addObserver(forName: .goBack, object: nil, queue: .main) { [weak self] _ in
                if self?.web?.canGoBack == true { self?.web?.goBack() }
            })
            observers.append(nc.addObserver(forName: .goForward, object: nil, queue: .main) { [weak self] _ in
                if self?.web?.canGoForward == true { self?.web?.goForward() }
            })
            observers.append(nc.addObserver(forName: .goHome, object: nil, queue: .main) { [weak self] _ in
                self?.web?.load(URLRequest(url: AppState.baseURL))
            })
            observers.append(nc.addObserver(forName: .reload, object: nil, queue: .main) { [weak self] _ in
                self?.web?.reload()
            })
        }

        deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }

        // 进度
        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            app.isLoading = true
            app.progress = 0.1
            observeProgress(webView)
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            app.progress = max(app.progress, 0.4)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            app.progress = 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                self.app.isLoading = false
                self.app.progress = 0
            }
            syncNavState(webView)
            detectLogin(webView)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            finishWithError()
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            finishWithError()
        }

        private func finishWithError() {
            app.isLoading = false
            app.progress = 0
            if let web = web { syncNavState(web) }
        }

        private func observeProgress(_ webView: WKWebView) {
            // 用一次轮询把 estimatedProgress 读进 SwiftUI（KVO 在 SwiftUI 封装里较啰嗦）
            guard webView.estimatedProgress < 1 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let self, let web = self.web else { return }
                self.app.progress = max(web.estimatedProgress, 0.15)
                if web.estimatedProgress < 1 { self.observeProgress(web) }
            }
        }

        private func syncNavState(_ web: WKWebView) {
            app.canGoBack = web.canGoBack
            app.canGoForward = web.canGoForward
        }

        /// 通过 localStorage 里的账号标记判断是否已登录
        private func detectLogin(_ web: WKWebView) {
            let js = """
            (function(){
              try{
                var keys = Object.keys(localStorage);
                return keys.some(function(k){
                  return /account|token|session|user/i.test(k) && (localStorage.getItem(k)||'').length > 0;
                });
              }catch(e){ return false; }
            })();
            """
            web.evaluateJavaScript(js) { [weak self] result, _ in
                if let flag = result as? Bool { self?.app.markLoggedIn(flag) }
            }
        }

        // target=_blank / window.open
        func webView(_ webView: WKWebView,
                     createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil,
               let url = navigationAction.request.url {
                webView.load(URLRequest(url: url))
            }
            return nil
        }

        // 外链与特殊 scheme
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow); return
            }
            let scheme = url.scheme?.lowercased() ?? ""
            let host = url.host?.lowercased() ?? ""

            // 站内放行
            if host.hasSuffix("dongpian16.com") || host.hasSuffix("dongpiandi.ai") || scheme == "about" {
                decisionHandler(.allow); return
            }

            // 外部 scheme（唤起 App / 商店）交给系统
            if ["http", "https"].contains(scheme) {
                UIApplication.shared.open(url)
                decisionHandler(.cancel); return
            }
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
        }
    }
}
