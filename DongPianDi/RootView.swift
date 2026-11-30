import SwiftUI
import WebKit

/// 主容器：原生外壳 + WKWebView + 原生播放器
struct RootView: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                ChannelBar()

                ZStack(alignment: .top) {
                    WebContainer()
                        .ignoresSafeArea(edges: .bottom)

                    if app.isLoading {
                        ProgressBar(value: app.progress)
                            .frame(height: 2)
                            .transition(.opacity)
                    }
                }

                BottomBar()
            }

            if app.isLoading && app.progress < 0.05 {
                SplashView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: app.isLoading)
        .sheet(isPresented: $app.showLoginSheet) {
            LoginView()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $app.showDownloads) {
            DownloadsView()
        }
        .sheet(isPresented: $app.showSettings) {
            SettingsView()
        }
        .fullScreenCover(item: $app.playerTarget) { target in
            PlayerScreen(
                url: target.url,
                title: target.title,
                dramaKey: target.dramaKey,
                onClose: { app.closePlayer() }
            )
        }
    }
}

// MARK: - 顶部频道栏
private struct ChannelBar: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Channel.allCases) { ch in
                        Button {
                            guard app.currentChannel != ch else { return }
                            app.currentChannel = ch
                            NotificationCenter.default.post(name: .navigateChannel, object: ch)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: ch.symbol)
                                    .font(.system(size: 12, weight: .semibold))
                                Text(ch.rawValue)
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                Capsule().fill(
                                    app.currentChannel == ch
                                    ? Theme.accent.opacity(0.22)
                                    : Color.white.opacity(0.05)
                                )
                            )
                            .overlay(
                                Capsule().stroke(
                                    app.currentChannel == ch
                                    ? Theme.accent.opacity(0.55)
                                    : Color.clear,
                                    lineWidth: 1
                                )
                            )
                            .foregroundStyle(app.currentChannel == ch ? Theme.accent : Theme.textSecondary)
                        }
                        .id(ch)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .onChange(of: app.currentChannel) { new in
                withAnimation { proxy.scrollTo(new, anchor: .center) }
            }
        }
        .background(Theme.surface)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.divider).frame(height: 0.5)
        }
    }
}

// MARK: - 底部工具条
private struct BottomBar: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        HStack(spacing: 0) {
            barButton("chevron.left", enabled: app.canGoBack) {
                NotificationCenter.default.post(name: .goBack, object: nil)
            }
            barButton("chevron.right", enabled: app.canGoForward) {
                NotificationCenter.default.post(name: .goForward, object: nil)
            }

            Spacer(minLength: 0)

            barButton("house", enabled: true) {
                NotificationCenter.default.post(name: .goHome, object: nil)
            }
            barButton("arrow.clockwise", enabled: true) {
                NotificationCenter.default.post(name: .reload, object: nil)
            }
            barButton("arrow.down.circle", enabled: true) {
                app.showDownloads = true
            }
            barButton("gearshape", enabled: true) {
                app.showSettings = true
            }
            barButton(app.isLoggedIn ? "person.crop.circle.fill" : "person.crop.circle",
                      enabled: true,
                      tint: app.isLoggedIn ? Theme.accent : Theme.textSecondary) {
                app.showLoginSheet = true
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 2)
        .background(Theme.surface)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.divider).frame(height: 0.5)
        }
    }

    private func barButton(_ system: String, enabled: Bool, tint: Color = Theme.textSecondary,
                           _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 16, weight: .medium))
                .frame(width: 40, height: 36)
                .foregroundStyle(enabled ? tint : tint.opacity(0.3))
        }
        .disabled(!enabled)
    }
}

// MARK: - 进度条
private struct ProgressBar: View {
    let value: Double
    var body: some View {
        GeometryReader { geo in
            Rectangle()
                .fill(Theme.accent)
                .frame(width: max(2, geo.size.width * value))
                .animation(.easeOut(duration: 0.2), value: value)
        }
    }
}

// MARK: - 通知名
extension Notification.Name {
    static let navigateChannel = Notification.Name("navigateChannel")
    static let goBack = Notification.Name("goBack")
    static let goForward = Notification.Name("goForward")
    static let goHome = Notification.Name("goHome")
    static let reload = Notification.Name("reload")
}
