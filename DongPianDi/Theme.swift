import SwiftUI
import WebKit

/// 配色取自站点：theme-color #ffcf32，背景 #0d0e10
enum Theme {
    static let accent = Color(red: 1.00, green: 0.81, blue: 0.20)      // #ffcf32
    static let background = Color(red: 0.051, green: 0.055, blue: 0.063) // #0d0e10
    static let surface = Color(red: 0.082, green: 0.086, blue: 0.098)    // 略亮于背景
    static let textPrimary = Color(white: 0.95)
    static let textSecondary = Color(white: 0.62)
    static let divider = Color(white: 0.18)
}

/// 启动页
struct SplashView: View {
    @State private var pulse = false
    @State private var rotate = false

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            VStack(spacing: 22) {
                ZStack {
                    Circle()
                        .fill(Theme.accent.opacity(0.12))
                        .frame(width: 118, height: 118)
                        .scaleEffect(pulse ? 1.08 : 0.92)

                    Circle()
                        .trim(from: 0, to: 0.7)
                        .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .frame(width: 86, height: 86)
                        .rotationEffect(.degrees(rotate ? 360 : 0))

                    Image(systemName: "play.fill")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(Theme.accent)
                        .offset(x: 3)
                }

                VStack(spacing: 6) {
                    Text("懂片帝")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("AI 找片 · 片单 · 播放")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { pulse = true }
            withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) { rotate = true }
        }
    }
}

/// 登录面板：说明 + 打开网页登录
struct LoginView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            VStack(spacing: 24) {
                Spacer(minLength: 12)

                Image(systemName: "person.crop.circle.badge.checkmark")
                    .font(.system(size: 54, weight: .light))
                    .foregroundStyle(Theme.accent)

                VStack(spacing: 8) {
                    Text(app.isLoggedIn ? "已登录" : "账号登录")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)

                    Text(app.isLoggedIn
                         ? "登录态已保存在本机，可直接使用收藏与片库同步。"
                         : "账号由站点统一管理。点击下方按钮进入网页版登录，登录成功后本机会自动记住。")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                }

                VStack(spacing: 12) {
                    Button {
                        dismiss()
                        NotificationCenter.default.post(name: .navigateChannel, object: Channel.aiSearch)
                    } label: {
                        Text(app.isLoggedIn ? "返回应用" : "打开网页登录")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(Theme.accent)
                            .foregroundStyle(Color.black)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if app.isLoggedIn {
                        Button {
                            clearLogin()
                        } label: {
                            Text("退出登录")
                                .font(.system(size: 15, weight: .medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Color.white.opacity(0.06))
                                .foregroundStyle(Theme.textPrimary)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
                .padding(.horizontal, 24)

                Spacer()
            }
            .padding(.top, 8)
        }
    }

    private func clearLogin() {
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        store.removeData(ofTypes: types, modifiedSince: .distantPast) {
            DispatchQueue.main.async {
                app.markLoggedIn(false)
                dismiss()
            }
        }
    }
}

