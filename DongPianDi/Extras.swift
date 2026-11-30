import SwiftUI
import AVFoundation
import AVKit
import WebKit

// MARK: - 下载管理（对齐官方 NativeDownloadManagerActivity）
struct DownloadsView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var store = DownloadStore.shared

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()

                if store.items.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 46, weight: .light))
                            .foregroundStyle(Theme.textSecondary.opacity(0.6))
                        Text("还没有已下载的影片")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.textSecondary)
                        Text("在网页里播放时，播放器右上角可保存到本地")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary.opacity(0.7))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 40)
                    }
                } else {
                    List {
                        ForEach(store.items) { item in
                            HStack(spacing: 12) {
                                Image(systemName: "film")
                                    .font(.system(size: 18))
                                    .foregroundStyle(Theme.accent)
                                    .frame(width: 30)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                    Text(sizeText(item.size))
                                        .font(.system(size: 11))
                                        .foregroundStyle(Theme.textSecondary)
                                }
                                Spacer()
                                Button {
                                    if let u = item.fileURL { app.openNativePlayer(url: u, title: item.title) }
                                } label: {
                                    Image(systemName: "play.circle.fill")
                                        .font(.system(size: 22))
                                        .foregroundStyle(Theme.accent)
                                }
                                .buttonStyle(.plain)
                            }
                            .listRowBackground(Theme.surface)
                        }
                        .onDelete { idx in
                            idx.forEach { store.remove(store.items[$0]) }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("下载管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundStyle(Theme.accent)
                }
                if !store.items.isEmpty {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("清空") { store.clearAll() }
                            .foregroundStyle(.red)
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func sizeText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

// MARK: - 下载存储
final class DownloadStore: ObservableObject {
    static let shared = DownloadStore()

    struct Item: Identifiable, Equatable {
        let id: String
        let title: String
        let path: String
        let size: Int64
        var fileURL: URL? {
            let u = URL(fileURLWithPath: path)
            return FileManager.default.fileExists(atPath: path) ? u : nil
        }
    }

    @Published var items: [Item] = []

    private var dir: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Downloads", isDirectory: true)
    }

    init() { reload() }

    func reload() {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let files = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]
        )) ?? []
        items = files.compactMap { u in
            let size = (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return Item(id: u.lastPathComponent,
                        title: u.deletingPathExtension().lastPathComponent,
                        path: u.path,
                        size: Int64(size))
        }
        .sorted { $0.title < $1.title }
    }

    func remove(_ item: Item) {
        try? FileManager.default.removeItem(atPath: item.path)
        reload()
    }

    func clearAll() {
        for i in items { try? FileManager.default.removeItem(atPath: i.path) }
        reload()
    }

    func destination(for name: String) -> URL {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safe = name.replacingOccurrences(of: "/", with: "_")
        return dir.appendingPathComponent(safe.hasSuffix(".mp4") ? safe : safe + ".mp4")
    }
}

// MARK: - 设置（对齐官方 AppDiagnosticsActivity + 设置）
struct SettingsView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var cacheSize = "计算中…"
    @State private var showDiag = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()

                List {
                    Section("播放") {
                        Toggle(isOn: Binding(
                            get: { app.webPlaybackMode },
                            set: { app.webPlaybackMode = $0 }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("用网页播放器").foregroundStyle(Theme.textPrimary)
                                Text("开启后可看到网页弹幕，但失去倍速/手势/画中画")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                        .tint(Theme.accent)
                        .listRowBackground(Theme.surface)

                        row("播放器", app.webPlaybackMode ? "网页 <video>" : "AVPlayer（原生）")
                        row("支持格式", "HLS / MP4")
                        row("投屏", "AirPlay")
                        row("画中画", "支持")
                    }

                    Section("存储") {
                        HStack {
                            Text("网页缓存").foregroundStyle(Theme.textPrimary)
                            Spacer()
                            Text(cacheSize).foregroundStyle(Theme.textSecondary)
                        }
                        .listRowBackground(Theme.surface)

                        Button {
                            clearCache()
                        } label: {
                            Text("清除网页缓存（会退出登录）")
                                .foregroundStyle(.red)
                        }
                        .listRowBackground(Theme.surface)
                    }

                    Section("诊断") {
                        Button {
                            showDiag = true
                        } label: {
                            Text("分享诊断日志").foregroundStyle(Theme.accent)
                        }
                        .listRowBackground(Theme.surface)
                    }

                    Section("关于") {
                        row("应用", "懂片帝 iOS")
                        row("版本", AppInfo.version)
                        row("构建", AppInfo.build)
                        row("Bundle ID", "com.yg.dongpiandi")
                        row("站点", AppState.baseURL.host ?? "-")
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }.foregroundStyle(Theme.accent)
                }
            }
            .sheet(isPresented: $showDiag) {
                DiagView()
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { calcCache() }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).foregroundStyle(Theme.textPrimary)
            Spacer()
            Text(v).foregroundStyle(Theme.textSecondary).lineLimit(1)
        }
        .listRowBackground(Theme.surface)
    }

    private func calcCache() {
        WKWebsiteDataStore.default().fetchDataRecords(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()
        ) { records in
            let mb = Double(records.count) * 0.35   // 粗略估算
            DispatchQueue.main.async {
                cacheSize = records.isEmpty ? "0 MB" : String(format: "%.1f MB（%d 条）", mb, records.count)
            }
        }
    }

    private func clearCache() {
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) {
            DispatchQueue.main.async {
                app.markLoggedIn(false)
                cacheSize = "0 MB"
            }
        }
    }
}

// MARK: - 诊断日志
struct DiagView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView {
                    Text(text)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                }
            }
            .navigationTitle("诊断信息")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }.foregroundStyle(Theme.accent)
                }
                ToolbarItem(placement: .navigationBarLeading) {
                    ShareLink(item: text) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .foregroundStyle(Theme.accent)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear(perform: build)
    }

    private func build() {
        let d = UIDevice.current
        var s = """
        懂片帝 iOS 诊断
        ────────────────
        时间        \(ISO8601DateFormatter().string(from: Date()))
        设备        \(d.model)
        系统        \(d.systemName) \(d.systemVersion)
        名称        \(d.name)
        屏幕        \(Int(UIScreen.main.bounds.width))×\(Int(UIScreen.main.bounds.height)) @\(Int(UIScreen.main.scale))x
        站点        \(AppState.baseURL.absoluteString)
        ────────────────
        网络
        """
        s += "\n状态        \(NetworkMonitor.shared.statusText)"
        s += "\n\n播放器"
        s += "\n引擎        AVPlayer"
        s += "\n画中画      \(AVPictureInPictureController.isPictureInPictureSupported() ? "支持" : "不支持")"
        s += "\nAirPlay     \(AVRouteDetector().isRouteDetectionEnabled ? "可用" : "未知")"
        s += "\n\n存储"
        let doc = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dl = doc.appendingPathComponent("Downloads")
        let n = (try? FileManager.default.contentsOfDirectory(at: dl, includingPropertiesForKeys: nil))?.count ?? 0
        s += "\n已下载      \(n) 个"
        text = s
    }
}

'// MARK: - 版本信息（从 Bundle 动态读取，永不写死）
enum AppInfo {
    static var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "?"
    }
    static var build: String {
        let b = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "?"
        return "\(b) · arm64"
    }
    static var bundleId: String {
        (Bundle.main.infoDictionary?["CFBundleIdentifier"] as? String) ?? "?"
    }
    static var displayName: String {
        (Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String) ?? "懂片帝"
    }
}

// MARK: - 网络状态'
import Network
final class NetworkMonitor: ObservableObject {
    static let shared = NetworkMonitor()
    private let mon = NWPathMonitor()
    @Published var statusText = "检测中…"

    init() {
        mon.pathUpdateHandler = { [weak self] path in
            let t: String
            if path.status != .satisfied { t = "无网络" }
            else if path.usesInterfaceType(.wifi) { t = "Wi-Fi" }
            else if path.usesInterfaceType(.cellular) { t = "蜂窝网络" }
            else { t = "其他" }
            DispatchQueue.main.async { self?.statusText = t }
        }
        mon.start(queue: .global(qos: .background))
    }
}
