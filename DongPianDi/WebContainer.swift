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
        cfg.websiteDataStore = .default()
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true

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

    static let userAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) " +
        "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    /// 注入脚本：抓媒体地址 + 首屏自检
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

      try{
        var oo = XMLHttpRequest.prototype.open;
        XMLHttpRequest.prototype.open = function(method, url){
          try{ report(url, 'xhr'); }catch(e){}
          return oo.apply(this, arguments);
        };
      }catch(e){}
    })();
    """

    /// 点击网页里指定文案的 tab / 链接
    static func clickJS(_ text: String) -> String {
        let esc = text.replacingOccurrences(of: "\\", with: "\\\\")
                      .replacingOccurrences(of: "'", with: "\\'")
        return """
        (function(){
          var NAME = '\(esc)';
          var sel = 'a,button,[role=tab],[role=button],[role=link],div,span,li,p';
          var all = document.querySelectorAll(sel);
          var vis = function(el){
            return el && el.offsetParent !== null && el.getBoundingClientRect().width > 0;
          };
          // 1) 完全匹配
          for (var i=0;i<all.length;i++){
            var t = (all[i].innerText || '').trim();
            if (t === NAME && vis(all[i])){
              all[i].click();
              return 'exact';
            }
          }
          // 2) 前缀匹配（如「电视剧」匹配「电视剧大全」）
          for (var j=0;j<all.length;j++){
            var t2 = (all[j].innerText || '').trim();
            if (t2.length > 0 && t2.length <= NAME.length + 6 && t2.indexOf(NAME) === 0 && vis(all[j])){
              all[j].click();
              return 'prefix';
            }
          }
          // 3) 链接 href 兜底
          var a = document.querySelector('a[href*="'+NAME+'"]');
          if (a){ a.click(); return 'href'; }
          return 'notfound';
        })();
        """
    }

    /// 首屏内容自检：返回正文长度
    static let blankCheckJS = """
    (function(){
      try{
        var r = document.getElementById('root') || document.body;
        if (!r) return 0;
        var t = (r.innerText || '').trim();
        return t.length;
      }catch(e){ return -1; }
    })();
    """

    // MARK: - Coordinator
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        private let app: AppState
        private weak var web: WKWebView?
        private var observers: [NSObjectProtocol] = []
        private var blankRetried = false

        init(_ app: AppState) { self.app = app }

        func attach(_ web: WKWebView) {
            self.web = web
            let nc = NotificationCenter.default

            observers.append(nc.addObserver(forName: .navigateChannel, object: nil, queue: .main) { [weak self] note in
                guard let ch = note.object as? Channel, let web = self?.web else { return }
                self?.app.currentChannel = ch
                self?.switchTo(ch, web: web)
            })
            observers.append(nc.addObserver(forName: .goBack, object: nil, queue: .main) { [weak self] _ in
                if self?.web?.canGoBack == true { self?.web?.goBack() }
            })
            observers.append(nc.addObserver(forName: .goForward, object: nil, queue: .main) { [weak self] _ in
                if self?.web?.canGoForward == true { self?.web?.goForward() }
            })
            observers.append(nc.addObserver(forName: .goHome, object: nil, queue: .main) { [weak self] _ in
                guard let web = self?.web else { return }
                self?.app.currentChannel = .home
                web.load(URLRequest(url: AppState.baseURL))
            })
            observers.append(nc.addObserver(forName: .reload, object: nil, queue: .main) { [weak self] _ in
                self?.web?.reload()
            })
            observers.append(nc.addObserver(forName: .requestNextEpisode, object: nil, queue: .main) { [weak self] _ in
                self?.app.closePlayer()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    self?.web?.evaluateJavaScript(WebContainer.nextEpisodeJS) { _, _ in }
                }
            })
            observers.append(nc.addObserver(forName: .requestWebPlayback, object: nil, queue: .main) { [weak self] _ in
                self?.app.closePlayer()
                self?.app.webPlaybackMode = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    self?.web?.evaluateJavaScript("document.querySelectorAll('video').forEach(function(v){try{v.play();}catch(e){}});") { _, _ in }
                }
            })
        }

        deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }

        /// 频道切换：有真实路由就跳转，没有就点网页里的 tab
        private func switchTo(_ ch: Channel, web: WKWebView) {
            if let path = ch.directPath {
                var comps = URLComponents(url: AppState.baseURL, resolvingAgainstBaseURL: false)
                comps?.path = path
                if let url = comps?.url { web.load(URLRequest(url: url)) }
            } else {
                // 先确保在首页，再点 tab
                let cur = web.url?.path ?? "/"
                if cur != "/" {
                    web.load(URLRequest(url: AppState.baseURL))
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                        web.evaluateJavaScript(WebContainer.clickJS(ch.clickText)) { _, _ in }
                    }
                } else {
                    web.evaluateJavaScript(WebContainer.clickJS(ch.clickText)) { result, _ in
                        if let s = result as? String, s == "notfound" {
                            // 找不到就滚到顶部让用户自己选
                            web.evaluateJavaScript("window.scrollTo({top:0,behavior:'smooth'});") { _, _ in }
                        }
                    }
                }
            }
        }

        // MARK: 原生播放器桥
        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            if app.webPlaybackMode { return }

            guard message.name == "nativePlayer",
                  let body = message.body as? [String: Any],
                  let raw = body["url"] as? String,
                  let url = URL(string: raw) else { return }

            web?.evaluateJavaScript(
                "document.querySelectorAll('video').forEach(function(v){try{v.pause();}catch(e){}});"
            )
            // 从网页里抓当前标题（比 app.currentTitle 准）
            let titleJS = "document.title || ''"
            web?.evaluateJavaScript(titleJS) { result, _ in
                let t = (result as? String) ?? ""
                DispatchQueue.main.async {
                    self.app.openNativePlayer(url: url,
                                              title: t.isEmpty ? self.app.currentTitle : t,
                                              currentPageURL: self.web?.url)
                }
            }
        }

        // MARK: 导航
        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            app.isLoading = true
            app.progress = 0.1
            blankRetried = false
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
            checkBlank(webView)
        }

        /// 首屏空白自检：React 未 hydrate 时自动重载一次
        private func checkBlank(_ web: WKWebView) {
            guard !blankRetried else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                guard let self else { return }
                web.evaluateJavaScript(WebContainer.blankCheckJS) { result, _ in
                    let len = (result as? Int) ?? (result as? Double).map { Int($0) } ?? -1
                    if len >= 0 && len < 60 && !self.blankRetried {
                        self.blankRetried = true
                        web.reload()
                    }
                }
            }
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

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow); return
            }
            let scheme = url.scheme?.lowercased() ?? ""
            let host = url.host?.lowercased() ?? ""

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

    /// 点击网页里的「下一集」
    static let nextEpisodeJS = """
    (function(){
      var T = ['下一集','下集','下一个','下一话','下一話','下一期'];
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
}
