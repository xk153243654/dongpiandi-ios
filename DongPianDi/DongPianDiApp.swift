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
    /// 「剧」的唯一键，用于片头片尾记忆
    let dramaKey: String
}

/// 全局状态
@MainActor
final class AppState: ObservableObject {
    /// 站点主地址（换域名只改这里）
    static let baseURL = URL(string: "https://dongpian16.com")!

    @Published var currentChannel: Channel = .aiSearch
    @Published var isLoading = true
    @Published var progress: Double = 0
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isLoggedIn = false
    @Published var showLoginSheet = false
    @Published var showSettings = false
    @Published var showDownloads = false
    /// 网页播放模式（用于看弹幕，开启后不再拦截成原生播放器）
    @Published var webPlaybackMode: Bool {
        didSet { UserDefaults.standard.set(webPlaybackMode, forKey: "dsh.dongpiandi.webPlaybackMode") }
    }

    /// 原生播放器目标
    @Published var playerTarget: PlayerTarget?
    @Published var currentTitle = "懂片帝"

    private var lastPlayedURL: String?

    init() {
        webPlaybackMode = UserDefaults.standard.bool(forKey: "dsh.dongpiandi.webPlaybackMode")
    }

    func markLoggedIn(_ value: Bool) {
        isLoggedIn = value
    }

    /// 打开原生播放器（同一地址短时间内不重复弹）
    func openNativePlayer(url: URL, title: String, currentPageURL: URL? = nil) {
        // 去重：同一 m3u8 在 2 秒内重复上报只处理一次
        let key = url.absoluteString
        if key == lastPlayedURL, playerTarget != nil { return }
        lastPlayedURL = key
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            if self?.lastPlayedURL == key { self?.lastPlayedURL = nil }
        }
        let dk = EpisodeMarkStore.dramaKey(from: currentPageURL, title: title)
        playerTarget = PlayerTarget(url: url, title: title.isEmpty ? "正在播放" : title, dramaKey: dk)
    }

    func closePlayer() {
        playerTarget = nil
    }
}

/// 顶部频道，对应站点 catalog_ui.channels
enum Channel: String, CaseIterable, Identifiable {
    case aiSearch = "AI找剧"
    case updates = "最近更新"
    case series = "电视剧"
    case movie = "电影"
    case anime = "动漫"
    case variety = "综艺"
    case shortDrama = "短剧"

    var id: String { rawValue }

    var path: String {
        switch self {
        case .aiSearch:   return "/"
        case .updates:    return "/updates"
        case .series:     return "/catalog/series"
        case .movie:      return "/catalog/movie"
        case .anime:      return "/catalog/anime"
        case .variety:    return "/catalog/variety"
        case .shortDrama: return "/catalog/short_drama"
        }
    }

    var symbol: String {
        switch self {
        case .aiSearch:   return "sparkles"
        case .updates:    return "clock.arrow.circlepath"
        case .series:     return "tv"
        case .movie:      return "film"
        case .anime:      return "sparkle"
        case .variety:    return "theatermasks"
        case .shortDrama: return "bolt.horizontal"
        }
    }
}
