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

        // 原生播放器桥
        let ucc = WKUserContentController()
        ucc.add(context.coordinator, name: "nativePlayer")
        ucc.addUserScript(WKUserScript(
            source: Self.hookScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        ))
        cfg.userContentController = ucc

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

    /// 注入脚本：hook <video> 与 fetch/XHR，抓出真实媒体地址交给原生播放器
    static let hookScript = """
    (function(){
      if (window.__dpHooked) return;
      window.__dpHooked = true;

      var MEDIA_RE = /\\.(m3u8|mp4|flv|mkv)(\\?|#|$)/i;

      function report(url, kind){
        try{
          if (!url || typeof url !== 'string') return;
          if (!MEDIA_RE.test(url)) return;
          if (url.startsWith('blob:') || url.startsWith('data:')) return;
          window.webkit.messageHandlers.nativePlayer.postMessage({
            type: 'media', url: url, kind: kind || 'unknown'
          });
        }catch(e){}
      }

      // 1) hook video.src 赋值
      try{
        var desc = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'src');
        if (desc && desc.set){
          Object.defineProperty(HTMLMediaElement.prototype, 'src', {
            get: desc.get,
            set: function(v){ report(v, 'video.src'); return desc.set.call(this, v); },
            configurable: true
          });
        }
      }catch(e){}

      // 2) hook source 标签
      try{
        var obs = new MutationObserver(function(muts){
          muts.forEach(function(m){
            m.addedNodes && m.addedNodes.forEach(function(n){
              if (n.tagName === 'SOURCE' && n.src) report(n.src, 'source');
            });
          });
        });
        obs.observe(document.documentElement, { childList: true, subtree: true });
      }catch(e){}

      // 3) hook fetch
      try{
        var of = window.fetch;
        window.fetch = function(input, init){
          try{
            var u = (typeof input === 'string') ? input : (input && input.url);
            report(u, 'fetch');
          }catch(e){}
          return of.apply(this, arguments);
        };
      }catch(e){}

      // 4) hook XHR
      try{
        var oo = XMLHttpRequest.prototype.open;
        XMLHttpRequest.prototype.open = function(method, url){
          try{ report(url, 'xhr'); }catch(e){}
          return oo.apply(this, arguments);
        };
      }catch(e){}

      // 5) 已有的 video 元素
      document.addEventListener('DOMContentLoaded', function(){
        try{
          Array.prototype.forEach.call(document.querySelectorAll('video'), function(v){
            if (v.src) report(v.src, 'existing');
            Array.prototype.forEach.call(v.querySelectorAll('source'), function(s){
              if (s.src) report(s.src, 'existing-source');
            });
          });
        }catch(e){}
      });
    })();
    """

    /// 点击网页里的「下一集」。多选择器兜底。
    static let nextEpisodeJS = """
    (function(){
      var T = ['下一集','下集','下一个','下一话','下一話','下一期','Next','next episode'];
      function txt(el){ return ((el.innerText||el.textContent||'')+'').trim(); }
      var all = document.querySelectorAll('button,a,[role=button],div,span,li');
      for (var i=0;i<all.length;i++){
        var t = txt(all[i]);
        if (!t || t.length > 12) continue;
        for (var k=0;k<T.length;k++){
          if (t === T[k] || t.indexOf(T[k]) === 0){
            try{ all[i].click(); return 'clicked:'+t; }catch(e){}
          }
        }
      }
      var aria = document.querySelector('[aria-label*="下一集"],[title*="下一集"],[class*="next"],[id*="next"]');
      if (aria){ try{ aria.click(); return 'clicked:aria'; }catch(e){} }
      return 'not-found';
    })();
    """

    // MARK: - Coordinator
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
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

            // 片尾到达 → 点网页里的「下一集」
            observers.append(nc.addObserver(forName: .requestNextEpisode, object: nil, queue: .main) { [weak self] _ in
                self?.app.closePlayer()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    self?.web?.evaluateJavaScript(WebContainer.nextEpisodeJS) { _, _ in }
                }
            })

            // 回到网页播放（看弹幕）
            observers.append(nc.addObserver(forName: .requestWebPlayback, object: nil, queue: .main) { [weak self] _ in
                self?.app.closePlayer()
                self?.app.webPlaybackMode = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    self?.web?.evaluateJavaScript("document.querySelectorAll('video').forEach(function(v){try{v.play();}catch(e){}});") { _, _ in }
                }
            })
        }

        deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }

        // MARK: 原生播放器桥
        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            // 网页播放模式：不拦截，交给网页自己的播放器（可看弹幕）
            if app.webPlaybackMode { return }

            guard message.name == "nativePlayer",
                  let body = message.body as? [String: Any],
                  let raw = body["url"] as? String,
                  let url = URL(string: raw) else { return }

            // 暂停网页里的播放，避免声画重叠
            web?.evaluateJavaScript(
                "document.querySelectorAll('video').forEach(function(v){try{v.pause();}catch(e){}});"
            )
            // 交给原生播放器
            DispatchQueue.main.async {
                self.app.openNativePlayer(url: url, title: self.app.currentTitle, currentPageURL: self.web?.url)
            }
        }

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
            if host.hasSuffix("dongpian16.com") || host.hasSuffix("dongpiandi.ai")
                || host.hasSuffix("dongpian3.com") || scheme == "about" {
                decisionHandler(.allow); return
            }

            if ["http", "https"].contains(scheme) {
                UIApplication.shared.open(url)
                decisionHandler(.cancel); return
            }
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
        }
    }
}
