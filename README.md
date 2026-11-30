# 懂片帝 iOS 客户端

> 目标站点：`https://dongpian16.com`（懂片帝AI）
> 复刻对象：官方 Android App `DongPianAI 0.1.29 (vc30)`
> 形态：SwiftUI 原生外壳 + WKWebView 内容层 + **原生 AVPlayer 播放器**
> 最低版本：iOS 16.0 · 架构：arm64 · 签名：无（TrollStore 专用）

---

## 版本状态

| 版本 | 状态 | 关键变化 |
|---|---|---|
| v1.0.0 | 已发布 | 纯 WebView 外壳 |
| **v2.0.0** | **当前** | **新增原生播放器、下载管理、设置与诊断** |

**ipа 下载**：[v2.0.0 Release](https://github.com/xk153243654/dongpiandi-ios/releases/latest)

---

## v2.0.0 新增与变更

### 🎬 原生播放器（核心新增）

v1.0 的播放完全依赖网页里的 `<video>`，体验受 WKWebView 限制。v2.0 通过 **JS 注入拦截媒体地址**，把视频交给系统 `AVPlayer` 原生播放。

**拦截实现**（`WebContainer.hookScript`）：

```javascript
1. hook HTMLMediaElement.prototype.src 的 setter
2. MutationObserver 监听新增的 <source> 标签
3. hook window.fetch
4. hook XMLHttpRequest.open
        ↓ 正则匹配 .m3u8 / .mp4 / .flv / .mkv
webkit.messageHandlers.nativePlayer.postMessage({ type:'media', url })
        ↓
暂停网页内 <video>，交给原生 AVPlayer
```

**播放器功能**（对齐官方 `NativePortrait/LandscapePlayerActivity`）：

| 功能 | 规格 |
|---|---|
| 倍速 | 0.5 / 0.75 / 1.0 / 1.25 / 1.5 / 2.0 / **3.0×**（7 档，命名对齐官方「极慢～极快+」） |
| 画面适应 | **适应**（aspect）/ **填满**（aspectFill）/ **拉伸**（resize），循环切换 |
| 手势 | 左右滑 = 进度（全宽 ≈ 120 秒）；上下滑 = 音量 / 亮度（左右半屏区分） |
| 画中画 | `AVPictureInPictureController` |
| 投屏 | **AirPlay**（`AVRoutePickerView`，替代官方 DLNA） |
| 快进快退 | ±15 秒 |
| 进度条 | 可拖动，实时预览时间 |
| 控制层 | 3.5 秒无操作自动隐藏 |
| 缓冲/错误 | 加载指示器 + 错误提示 + 重试 |

### 📥 下载管理（新增）

- 入口：底部工具条第 5 个按钮
- 功能：列出本地已下载文件、显示体积、播放、单条删除、清空全部
- 存储位置：App 沙盒 `Documents/Downloads/`
- 支持 **iOS「文件」App** 直接访问（`UIFileSharingEnabled` + `LSSupportsOpeningDocumentsInPlace`）

### ⚙️ 设置与诊断（新增）

- 入口：底部工具条第 6 个按钮
- 存储：显示网页缓存占用、一键清除（会同时退出登录）
- 诊断：设备型号、系统版本、屏幕规格、网络状态、播放器能力、已下载数量，支持系统分享

### 🔧 其他改进

| 项 | v1.0 | v2.0 |
|---|---|---|
| 底部按钮 | 5 个 | **7 个**（+ 下载 + 设置） |
| 域名白名单 | 2 个 | **3 个**（新增 `dongpian3.com`，官方 App 主域） |
| 后台播放 | ❌ | ✅ `UIBackgroundModes: audio` |
| 播放去重 | — | ✅ 相同地址 2 秒内不重复弹窗 |
| iOS 16 兼容 | ⚠️ 用了 iOS 17 API | ✅ 全部降级（`onChange` 单参数、`navigationBarTrailing`） |

---

## 从官方 APK 逆向出的结构

APK 信息：`DongPianAI_0_1_29_vc30_external_updates_release_20261120_202136.apk`（4.63 MB）

**技术栈判定**：Kotlin + Jetpack Compose + ExoPlayer(Media3)
> 依据：无 `layout/` XML、仅两个 Compose JNI 库、dex 内含 `HlsMediaSource` / `DashMediaSource`

**Activity 清单与对应实现**：

| 官方 Activity | 本工程实现 |
|---|---|
| `StartActivity` | `SplashView` |
| `MainActivity` | `RootView` |
| `InternalWebViewActivity` | `WebContainer`（同架构：官方也复用网页） |
| `NativePortraitPlayerActivity` | `PlayerScreen` |
| `NativeLandscapePlayerActivity` | `PlayerScreen`（横屏自适应） |
| `NativeDownloadManagerActivity` | `DownloadsView` |
| `AppDiagnosticsActivity` | `DiagView` |
| `QrScannerActivity`（投屏配对） | **AirPlay**（iOS 原生方案） |
| `OfflineRecoveryActivity` | — 未实现 |
| `ParentActivity`（家长控制） | — 未实现 |

**从 dex 提取的 307 条中文文案**，用于对齐功能命名（如「画面已适应」「当前线路播放失败，请重试或选择线路」）。

---

## 站点技术分析

### 接口清单（`/v1/` 前缀）

```
/v1/runtime/bootstrap        启动配置（无需签名）
/v1/announcements/manifest   公告
/v1/suggest                  搜索建议
/v1/threads                  AI 找片对话线程
/v1/users/password/login     账号登录
/v1/users/password/register  注册
/v1/users/me                 用户信息 / 收藏 / 片库同步 / 配额
/v1/users/me/favorites
/v1/users/me/library/status
/v1/users/me/library/sync
/v1/users/me/quota
/v1/users/me/preferences
/v1/tv-cast/devices          投屏设备
/v1/tv-cast/pairings/confirm
/v1/tv-cast/ws
```

### 请求签名机制（已逆向但未采用）

```
算法      HMAC-SHA256
消息      "{METHOD} {pathname}{search} {timestamp} {nonce}"
密钥      8b9a908a05eac640e1ee06f52acaa741bfe4ba9e004eeffdbeb635e532e06666
请求头    x-ai-movie-timestamp / nonce / signature
         x-ai-movie-client-name: movie-search-frontend
         x-ai-movie-client-version: 1.0.0
         x-ai-movie-build-version: dongpiandi-v2026.11.30.3-...-web
         x-ai-movie-protocol-version: 2026-07-05.library-v2.playback-v1
```

**实测结论**：用 Node.js 与 PowerShell 各实现一次、时间偏差校准到 5 秒内、请求头补全，服务端仍返回 `Invalid request signature`。

→ 前端密钥不是服务端实际校验用的，或存在未公开的动态因子。
→ **因此不采用纯原生方案**，改用 WKWebView：签名由网页自己的 JS 计算，永远跟站点同步。

---

## 工程结构

```
DongPianDi-iOS/
├── .github/workflows/build.yml   GitHub Actions 云编译（产出未签名 ipa）
├── project.yml                   XcodeGen 配置
└── DongPianDi/
    ├── DongPianDiApp.swift       入口 + AppState + Channel + PlayerTarget
    ├── RootView.swift            主布局（频道栏 / 内容 / 底部 7 按钮 / 启动页）
    ├── WebContainer.swift        WKWebView + JS 拦截 + 导航代理
    ├── PlayerScreen.swift        原生播放器（AVPlayer + 状态机）
    ├── PlayerControls.swift      播放器 UI（进度条 / 倍速 / 手势 / AirPlay / 画中画）
    ├── Extras.swift              下载管理 + 设置 + 诊断 + 网络监测
    ├── Theme.swift               配色 + 启动页 + 登录面板
    ├── Info.plist                ATS / 后台音频 / 文件共享 / 暗色 / 竖屏
    └── Assets.xcassets/          AppIcon + AccentColor
```

---

## 编译与安装

### 云端编译（推荐，无需 Mac）

仓库已配置 GitHub Actions，推到 `main` 自动编译：

```
1. 修改代码 → 提交
2. Actions 自动跑：XcodeGen → xcodebuild → 打包 ipa → 上传 artifact
3. 从 Release 或 artifact 下载 ipa
```

关键编译参数：

```bash
xcodebuild \
  -project DongPianDi.xcodeproj -scheme DongPianDi \
  -configuration Release -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO
```

> Runner 必须用 `macos-latest`（`macos-14` 在免费账户会被直接取消），且仓库需为 **public**。

### 本地编译（有 Mac）

```bash
brew install xcodegen
xcodegen generate
open DongPianDi.xcodeproj
```

### 安装

ipa 未签名，配合 **TrollStore（巨魔）** 使用：

```
TrollStore → 设置 → Install from URL → 粘贴 Release 里的直链
或：浏览器下载 ipa → 分享 → 用 TrollStore 打开
```

---

## 已知限制

| 项 | 原因 |
|---|---|
| **弹幕** | 官方弹幕接口未在 dex 暴露 |
| **片头片尾自动跳过** | 需要每集标记数据，接口未暴露 |
| **词元配额显示** | 网页内有，原生层拿不到 |
| **DLNA 投屏** | iOS 用 AirPlay 替代；不支持 AirPlay 的电视需额外实现 DLNA |
| **应用内更新** | 巨魔安装，更新靠重新下载 ipa |
| **MSE 播放器** | 若站点用 `blob:` 地址，拦截不到，需退回网页播放 |

---

## 站点性质说明

从 `bootstrap` 的 `app_experience` 读到：

```json
"player_info": {
  "auto_flip": { "enabled": true, "default_ad_targeting": { "content_kinds": ["adult"] } }
}
"showcase_grid": {
  "items": [
    { "label": "PG电子",   "target_url": "https://84159094.com"  },
    { "label": "开元棋牌", "target_url": "https://www.59646886.com" },
    { "label": "V88体育",  "target_url": "https://www.88841085.com" },
    { "label": "小雅直播", "target_url": "https://30153549.com"  }
  ]
}
```

该站商业模式为**盗版影视 + 博彩广告联盟**，播放器内置自动轮播广告位。

本工程仅做客户端外壳，**不含任何广告拦截**。自用可以，分发需自行承担后果（App Store 必拒，仅自签 / 巨魔可用）。

---

## 版本历史

### v2.0.0（当前）
- 新增原生 AVPlayer 播放器（JS 拦截 m3u8/mp4）
- 倍速 7 档、画面适应 3 档、手势控制、画中画、AirPlay
- 新增下载管理、设置页、诊断日志
- 修复 iOS 17 专属 API（`onChange` 双参数、`.topBarTrailing`）
- 域名白名单新增 `dongpian3.com`
- 后台音频播放

### v1.0.0
- SwiftUI 外壳 + WKWebView
- 7 频道切换、进度条、前进/后退/刷新/登录
- 登录态持久化（`WKWebsiteDataStore`）
