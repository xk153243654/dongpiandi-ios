import SwiftUI

@main
struct DongPianDiApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .preferredColorScheme(.dark)
        }
    }
}

/// 播放目标
struct PlayerTarget: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    let title: String
    let dramaKey: String
}

/// 全局状态
@MainActor
final class AppState: ObservableObject {
    static let baseURL = URL(string: "https://dongpian16.com")!

    @Published var currentChannel: Channel = .home
    @Published var isLoading = true
    @Published var progress: Double = 0
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isLoggedIn = false
    @Published var showLoginSheet = false
    @Published var showSettings = false
    @Published var showDownloads = false

    /// 网页播放模式（可看弹幕）
    @Published var webPlaybackMode: Bool {
        didSet { UserDefaults.standard.set(webPlaybackMode, forKey: "dsh.dongpiandi.webPlaybackMode") }
    }

    @Published var playerTarget: PlayerTarget?
    @Published var currentTitle = "懂片帝"

    private var lastPlayedURL: String?

    init() {
        webPlaybackMode = UserDefaults.standard.bool(forKey: "dsh.dongpiandi.webPlaybackMode")
    }

    func markLoggedIn(_ value: Bool) { isLoggedIn = value }

    func openNativePlayer(url: URL, title: String, currentPageURL: URL? = nil) {
        let key = url.absoluteString
        if key == lastPlayedURL, playerTarget != nil { return }
        lastPlayedURL = key
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            if self?.lastPlayedURL == key { self?.lastPlayedURL = nil }
        }
        let dk = EpisodeMarkStore.dramaKey(from: currentPageURL, title: title)
        playerTarget = PlayerTarget(url: url,
                                    title: title.isEmpty ? "正在播放" : title,
                                    dramaKey: dk)
    }

    func closePlayer() { playerTarget = nil }
}

/// 顶部频道
///
/// 实测（Chrome CDP 抓渲染后 DOM）：站点只有这 5 个真实页面。
/// 「电视剧 / 电影 / 动漫 / 综艺」在站点里只是首页的区块标题（<h3>），没有独立列表页，
/// /library/* 一律 404。所以分类需求改由「搜索」承接。
enum Channel: String, CaseIterable, Identifiable {
    case home = "首页"
    case updates = "追剧周表"
    case shortDrama = "短剧"
    case playlists = "片单"
    case mine = "我的"
    case search = "搜索"

    var id: String { rawValue }

    var path: String? {
        switch self {
        case .home:       return "/"
        case .updates:    return "/updates"
        case .shortDrama: return "/short-drama"
        case .playlists:  return "/playlists"
        case .mine:       return "/me"
        case .search:     return nil          // 站内搜索需要交互触发
        }
    }

    var symbol: String {
        switch self {
        case .home:       return "house.fill"
        case .updates:    return "calendar"
        case .shortDrama: return "bolt.horizontal"
        case .playlists:  return "square.stack"
        case .mine:       return "person"
        case .search:     return "magnifyingglass"
        }
    }
}
