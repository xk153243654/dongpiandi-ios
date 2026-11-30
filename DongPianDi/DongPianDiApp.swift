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
/// 注意：站点真实路由只有 `/`、`/updates`、`/short-drama`、`/playlists`、`/me`、`/player/:id`。
/// 「电视剧 / 电影 / 动漫 / 综艺」是首页内部的分类 tab，没有独立 URL。
/// 所以这里不写死路径，改为「直接点网页里的同名元素」，永远不会 404。
enum Channel: String, CaseIterable, Identifiable {
    case home = "首页"
    case updates = "最近更新"
    case series = "电视剧"
    case movie = "电影"
    case anime = "动漫"
    case variety = "综艺"
    case shortDrama = "短剧"

    var id: String { rawValue }

    /// 真实存在的路由；nil 表示需要点击网页内的 tab
    var directPath: String? {
        switch self {
        case .home:       return "/"
        case .updates:    return "/updates"
        case .shortDrama: return "/short-drama"
        default:          return nil          // series / movie / anime / variety
        }
    }

    /// 网页里要点击的文案（用于 JS 匹配）
    var clickText: String {
        switch self {
        case .home:       return "首页"
        case .updates:    return "最近更新"
        case .series:     return "电视剧"
        case .movie:      return "电影"
        case .anime:      return "动漫"
        case .variety:    return "综艺"
        case .shortDrama: return "短剧"
        }
    }

    var symbol: String {
        switch self {
        case .home:       return "house.fill"
        case .updates:    return "clock.arrow.circlepath"
        case .series:     return "tv"
        case .movie:      return "film"
        case .anime:      return "sparkle"
        case .variety:    return "theatermasks"
        case .shortDrama: return "bolt.horizontal"
        }
    }
}
