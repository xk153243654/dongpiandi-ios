# 懂片帝 iOS 客户端

> 目标站点：`https://dongpian16.com`（懂片帝AI）
> 复刻对象：官方 Android App `DongPianAI 0.1.29 (vc30)`
> 形态：SwiftUI 原生外壳 + WKWebView 内容层 + **原生 AVPlayer 播放器**
> 最低版本：iOS 16.0 · 架构：arm64 · 签名：无（TrollStore 专用）

---

## 当前版本：v2.4.0

[下载最新 ipa](https://github.com/xk153243654/dongpiandi-ios/releases/latest)

| 版本 | 主要变化 |
|---|---|
| v1.0.0 | 纯 WebView 外壳 |
| v2.0.0 | 新增原生播放器、下载管理、设置与诊断 |
| v2.1.0 | 片头片尾打点、App 图标、弹幕模式 |
| v2.2.0 | 修栏目 404（改 JS 点击）、修版本号、横屏支持 |
| v2.3.0 | **修复无限刷新循环**、版本号改动态读取、重建编码损坏的 Extras.swift |
| **v2.4.0** | **频道栏对齐站点真实结构**、删除不存在的分类入口 |

---

## v2.4.0 变更详情

### 频道栏改为站点真实页面

上一版的频道栏用的是推测的 `/catalog/*` 路由，全部 404。这一版用 Chrome CDP 抓取渲染后的 DOM，实测出站点真实结构：

| 路径 | 实测结果 | 内容 |
|---|---|---|
| `/` | ✅ | 首页（AI 找剧 + 热播 + 追剧日历 + 更新流） |
| `/updates` | ✅ | 追剧周表 |
| `/short-drama` | ✅ | 短剧 |
| `/playlists` | ✅ | 片单 |
| `/me` | ✅ | 我的 |
| `/player/:id` | ✅ | 播放页 |
| `/library/series` | ❌ 404 | 不存在 |
| `/library/movie` | ❌ 404 | 不存在 |
| `/library/anime` | ❌ 404 | 不存在 |
| `/library/variety` | ❌ 404 | 不存在 |
| `/library` | ❌ 404 | 不存在 |

**底部导航实测只有 4 个**：首页 / 短剧 / 片单 / 我的。

### 「电视剧 / 电影 / 动漫 / 综艺」为什么点不了

DOM 探测结果：

```json
"keywords": {
  "电视剧": [{"tag":"H3", "cls":""}],
  "电影":   [{"tag":"H3", "cls":""}],
  "动漫":   [{"tag":"H3", "cls":""}],
  "综艺":   [{"tag":"H3", "cls":""}]
}
```

它们只是首页里的 **`<h3>` 区块标题文字**，不是可点击的 tab，也没有对应的列表页。**网站本身就没有分类浏览功能。**

同时，`/v1/runtime/bootstrap` 返回的 `catalog_ui.catalogs` 里虽然定义了 movie / series / anime / variety / short_drama 的筛选条件（题材、地区、语言、年份、排序），但没有对应的前端路由入口——说明该功能未上线或已下线。

### 现在的频道栏

```
首页 / 追剧周表 / 短剧 / 片单 / 我的 / 搜索
```

分类需求改由「搜索」承接：点击搜索会自动跳 `/s` 并聚焦站内搜索框。

---

## 从官方 APK 逆向出的结构

APK：`DongPianAI_0_1_29_vc30_external_updates_release_20261120_202136.apk`（4.63 MB）

**技术栈**：Kotlin + Jetpack Compose + ExoPlayer(Media3)
> 依据：无 `layout/` XML、仅两个 Compose JNI 库、dex 内含 `HlsMediaSource` / `DashMediaSource`

| 官方 Activity | 本工程实现 |
|---|---|
| `StartActivity` | `SplashView` |
| `MainActivity` | `RootView` |
| `InternalWebViewActivity` | `WebContainer`（同架构：官方也复用网页） |
| `NativePortraitPlayerActivity` | `PlayerScreen` |
| `NativeLandscapePlayerActivity` | `PlayerScreen`（横屏自适应） |
| `NativeDownloadManagerActivity` | `DownloadsView` |
| `AppDiagnosticsActivity` | `DiagView` |
| `QrScannerActivity`（投屏） | **AirPlay** |
| `OfflineRecoveryActivity` | 未实现 |
| `ParentActivity`（家长控制） | 未实现 |

从 dex 提取 307 条中文文案用于对齐命名（如「画面已适应」「当前线路播放失败，请重试或选择线路」）。

---

## 功能清单

### 原生播放器

| 功能 | 规格 |
|---|---|
| 引擎 | AVPlayer（HLS / MP4） |
| 拦截方式 | JS hook `HTMLMediaElement.src` / `fetch` / `XHR`，匹配 `.m3u8/.mp4/.flv/.mkv` |
| 倍速 | 0.5 / 0.75 / 1.0 / 1.25 / 1.5 / 2.0 / 3.0× |
| 画面适应 | 适应 / 填满 / 拉伸（循环切换） |
| 手势 | 左右滑 = 进度（全宽 ≈ 120 秒）；上下滑 = 音量 / 亮度 |
| 快进快退 | ±15 秒 |
| 画中画 | `AVPictureInPictureController` |
| 投屏 | AirPlay（`AVRoutePickerView`） |
| 进度条 | 可拖动，并显示片头/片尾标记线 |

### 片头片尾（手动打点）

播放器底部**固定行**有两个按钮：

```
[○ 片头]  [○ 片尾]      播到位置点一下即可记录
```

| 操作 | 效果 |
|---|---|
| 按「片头」 | 记录当前秒数为跳过点，按钮变 `✓ 片头 01:35` |
| 再按一次 | 取消记录 |
| 按「片尾」 | 记录当前秒数为结束点，按钮变 `✓ 片尾 42:10` |
| 再按一次 | 取消记录 |
| 下次播放 | 自动 seek 到片头点 |
| 播到片尾 | 自动点网页里的「下一集」 |

**记忆维度**：按「剧」不按「集」。从 URL 提取剧 ID（`/player/av_xxx` → `av_xxx`），同一部剧所有集共用。

### 弹幕

原生播放器会全屏覆盖网页，导致网页弹幕不可见。提供两种模式：

| 模式 | 弹幕 | 倍速/手势/画中画 |
|---|---|---|
| 原生 AVPlayer（默认） | ❌ | ✅ |
| 网页播放器 | ✅ | ❌ |

切换入口：播放器底部「弹幕」按钮，或 设置 → 播放 → 用网页播放器。选择会持久化。

### 其他

- 下载管理（本地文件列表 / 播放 / 删除）
- 设置页（播放模式、片头片尾记录管理、缓存清理）
- 诊断日志（设备、系统、屏幕、网络、播放器能力，可分享）
- 后台音频播放（`UIBackgroundModes: audio`）
- 横屏支持（`LandscapeLeft/Right`）

---

## 站点技术分析

### 接口清单

```
/v1/runtime/bootstrap        启动配置（无需签名）
/v1/announcements/manifest   公告
/v1/suggest                  搜索建议
/v1/threads                  AI 找片对话线程
/v1/users/password/login     登录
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

### 请求签名（已逆向，未采用）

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

实测：用 Node.js 与 PowerShell 各实现一次、时间偏差校准到 5 秒内、请求头补全，服务端仍返回 `Invalid request signature`。

→ 前端密钥不是服务端实际校验用的，或存在未公开的动态因子。
→ 因此不走纯原生方案，改用 WKWebView：签名由网页自己的 JS 计算，永远跟站点同步。

---

## 工程结构

```
DongPianDi-iOS/
├── .github/workflows/build.yml   GitHub Actions 云编译（产出未签名 ipa）
├── project.yml                   XcodeGen 配置（版本号唯一来源）
└── DongPianDi/
    ├── DongPianDiApp.swift       入口 + AppState + Channel + PlayerTarget
    ├── RootView.swift            主布局（频道栏 / 内容 / 底部 7 按钮 / 启动页）
    ├── WebContainer.swift        WKWebView + JS 拦截 + 导航代理
    ├── PlayerScreen.swift        原生播放器（AVPlayer + 状态机）
    ├── PlayerControls.swift      播放器 UI（进度条 / 倍速 / 片头片尾 / 手势）
    ├── EpisodeMarks.swift        片头片尾存储（按剧记忆）
    ├── Extras.swift              下载管理 + 设置 + 诊断 + 版本信息
    ├── Theme.swift               配色 + 启动页 + 登录面板
    ├── Info.plist                ATS / 后台音频 / 文件共享 / 横屏 / 暗色
    └── Assets.xcassets/          AppIcon（1024×1024）+ AccentColor
```

---

## 编译与安装

### 云端编译（无需 Mac）

推到 `main` 自动触发：

```bash
xcodebuild \
  -project DongPianDi.xcodeproj -scheme DongPianDi \
  -configuration Release -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO
```

> Runner 必须用 `macos-latest`（`macos-14` 在免费账户会被直接取消），仓库需为 **public**。

### 本地编译（有 Mac）

```bash
brew install xcodegen
xcodegen generate
open DongPianDi.xcodeproj
```

### 安装

ipa 未签名，配合 **TrollStore（巨魔）**：

```
TrollStore → 设置 → Install from URL → 粘贴 Release 直链
或：浏览器下载 ipa → 分享 → 用 TrollStore 打开
```

---

## 已知限制

| 项 | 原因 |
|---|---|
| **分类浏览（电视剧/电影/动漫/综艺）** | 站点无此功能，只有首页 `<h3>` 标题 |
| **弹幕（原生模式下）** | 需弹幕接口，dex 未暴露；可切网页播放器查看 |
| **片头片尾自动识别** | 需每集标记数据，接口未暴露；现为手动打点 |
| **词元配额显示** | 网页内有，原生层拿不到 |
| **DLNA 投屏** | iOS 用 AirPlay 替代 |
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
    { "label": "V88体育",  "target_url": "https://www.88841085.com" }
  ]
}
```

该站商业模式为**盗版影视 + 博彩广告联盟**，播放器内置自动轮播广告位。

本工程仅做客户端外壳，**不含任何广告拦截**。自用可以，分发需自行承担后果（App Store 必拒，仅自签 / 巨魔可用）。

---

## 版本历史

### v2.4.0
- 频道栏改为站点真实页面（首页 / 追剧周表 / 短剧 / 片单 / 我的 / 搜索）
- 删除不存在的「电视剧/电影/动漫/综艺」入口
- 搜索频道自动聚焦站内搜索框

### v2.3.0
- **修复无限刷新循环**（删除首屏空白自动 reload 的错误重置逻辑）
- 版本号改为从 Bundle 动态读取
- 重建 Extras.swift（修复编码损坏导致的编译失败）

### v2.2.0
- 栏目 404 修复尝试（JS 点击网页 tab，但目标元素不存在）
- 版本号写死问题修复
- 横屏支持
- 片头片尾按钮提到固定行

### v2.1.0
- 片头片尾手动打点
- App 图标（1024×1024）
- 弹幕模式切换

### v2.0.0
- 原生 AVPlayer 播放器（JS 拦截 m3u8/mp4）
- 倍速 7 档、画面适应 3 档、手势、画中画、AirPlay
- 下载管理、设置、诊断日志

### v1.0.0
- SwiftUI 外壳 + WKWebView
- 频道切换、进度条、前进/后退/刷新/登录
