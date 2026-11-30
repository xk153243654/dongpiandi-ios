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

/// 全局状态：负责登录探测、主题、频道切换
@MainActor
final class AppState: ObservableObject {
    /// 站点主地址（如需换域名，只改这里）
    static let baseURL = URL(string: "https://dongpian16.com")!

    @Published var currentChannel: Channel = .aiSearch
    @Published var isLoading = true
    @Published var progress: Double = 0
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isLoggedIn = false
    @Published var showLoginSheet = false

    /// 需要网页把登录态同步回来时用
    func markLoggedIn(_ value: Bool) {
        isLoggedIn = value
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

    /// 站点路由（依据 catalog_ui.channels 的 key 推断）
    var path: String {
        switch self {
        case .aiSearch:  return "/"
        case .updates:   return "/updates"
        case .series:    return "/catalog/series"
        case .movie:     return "/catalog/movie"
        case .anime:     return "/catalog/anime"
        case .variety:   return "/catalog/variety"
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
