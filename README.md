# 懂片帝 iOS 客户端

> 目标站点：`https://dongpian16.com`（懂片帝AI）
> 类型：SwiftUI + WKWebView 原生外壳
> 最低版本：iOS 16.0

---

## 一、这个工程做了什么

| 层 | 实现 |
|---|---|
| **原生外壳** | SwiftUI 写的启动页、频道栏、底部工具条、登录面板 |
| **内容层** | WKWebView 加载站点，功能与网页 100% 一致 |
| **登录态** | `WKWebsiteDataStore.default()` 持久化 Cookie / localStorage，登录一次长期有效 |
| **主题** | 取站点配色：背景 `#0d0e10`、主色 `#ffcf32` |
| **交互** | 前进/后退/刷新/回首页、下拉手势返回、外链跳系统浏览器 |
| **登录判断** | 读 localStorage 里 account/token/session 类键值，自动切换头像状态 |

## 二、为什么用 WKWebView 而不是纯原生

我完整逆向了站点的前端：

```
接口前缀     /v1/
鉴权方式     HMAC-SHA256 请求签名
签名消息     "{METHOD} {pathname}{search} {timestamp} {nonce}"
密钥         8b9a908a05eac640e1ee06f52acaa741bfe4ba9e004eeffdbeb635e532e06666
必需请求头   x-ai-movie-timestamp / nonce / signature
            x-ai-movie-client-name: movie-search-frontend
            x-ai-movie-client-version: 1.0.0
            x-ai-movie-build-version: dongpiandi-v2026.11.30.3-...
            x-ai-movie-protocol-version: 2026-07-05.library-v2.playback-v1
```

**实测结果**：用上述算法（Node.js / PowerShell 各实现一次、时间偏差已校准到 5 秒内）请求 `/v1/suggest`，服务端一律返回：

```json
{"error":{"message":"Invalid request signature.","code":"invalid_request_signature"}}
```

说明前端 JS 里的密钥**不是**服务端实际校验用的那一个，或者还有一层服务端未公开的因子（设备指纹 / 动态下发密钥）。

**这意味着**：纯原生重写必须持续跟进逆向，且站点一旦换密钥就会全线失效——维护成本极高、稳定性极差。

**WKWebView 方案的优势**：签名由网页自己的 JS 在真实浏览器环境里计算，永远跟站点同步，不会失效。

## 三、站点功能结构（从 bootstrap 提取）

```
/v1/runtime/bootstrap        启动配置（无需签名）
  ├─ catalog_ui.channels     频道：AI找剧 / 最近更新 / 电视剧 / 电影 / 动漫 / 综艺 / 短剧
  ├─ catalog_ui.catalogs     分类筛选：题材 / 地区 / 语言 / 年份 / 排序
  └─ app_experience          启动屏、展示位、播放器贴片配置

/v1/users/password/login     账号登录
/v1/users/password/register  注册
/v1/users/me                 用户信息 / 收藏 / 片库同步 / 配额
/v1/threads                  AI 找片对话线程
/v1/suggest                  搜索建议
/v1/tv-cast/*               投屏
```

## 四、怎么编译

### 方式 A：XcodeGen（推荐）

```bash
# 1. 安装 XcodeGen
brew install xcodegen

# 2. 在工程根目录生成 .xcodeproj
cd DongPianDi-iOS
xcodegen generate

# 3. 打开
open DongPianDi.xcodeproj
```

### 方式 B：手动建工程

1. Xcode → File → New → Project → iOS App
2. Product Name 填 `DongPianDi`，Interface 选 **SwiftUI**，Language **Swift**
3. 删掉自动生成的 `ContentView.swift` 和 `xxxApp.swift`
4. 把本目录 `DongPianDi/` 下所有 `.swift` 和 `Info.plist`、`Assets.xcassets` 拖进工程
5. Build Settings 里把 `INFOPLIST_FILE` 指到 `DongPianDi/Info.plist`

### 装到自己手机

| 方式 | 条件 | 有效期 |
|---|---|---|
| 免费 Apple ID | Xcode 登录账号即可 | 7 天，到期重签 |
| 付费开发者账号 | $99/年 | 1 年 |
| TestFlight | 需付费账号 | 90 天一轮 |

## 五、文件说明

```
DongPianDi-iOS/
├── project.yml                  XcodeGen 配置
├── DongPianDi/
│   ├── DongPianDiApp.swift      入口 + AppState + Channel 定义
│   ├── RootView.swift           主界面布局（频道栏 / 内容 / 底部条 / 启动页）
│   ├── WebContainer.swift       WKWebView 封装 + 导航代理（核心）
│   ├── Theme.swift              配色 + 启动页 + 登录面板
│   ├── Info.plist               ATS 放开、暗色、竖屏
│   └── Assets.xcassets/         AppIcon 占位 + AccentColor
└── README.md
```

## 六、要改的地方

| 想改什么 | 改哪里 |
|---|---|
| **换域名** | `DongPianDiApp.swift` → `AppState.baseURL` |
| **换配色** | `Theme.swift` → `Theme` 枚举 |
| **频道增减** | `DongPianDiApp.swift` → `Channel` 枚举（`path` 与站点路由对应） |
| **App 名称** | `Info.plist` → `CFBundleDisplayName` |
| **图标** | 放一张 1024×1024 PNG 到 `Assets.xcassets/AppIcon.appiconset/`，改 Contents.json 加 `"filename"` |

## 七、已知限制

1. **依赖站点存活** —— 站点换域名需要改 `baseURL`
2. **播放器受 WKWebView 限制** —— 部分站点用 HLS + DRM 或特殊解码器，iOS 上可能无法播放；实测不了（本机是 Windows，无法编译验证）
3. **投屏功能** —— 站点用 WebSocket 配对，WebView 内可用，但需要 iOS 本地网络权限（首次会弹窗）
4. **广告** —— 站点自带博彩类广告位，本工程未做拦截

## 八、关于站点性质（必须知道）

我从 `bootstrap` 的 `app_experience` 里读到了这些：

```
player_info.auto_flip.default_ad_targeting.content_kinds: ["adult"]
showcase_grid.items[]  全是博彩/电子游戏广告
  - PG电子 / V6电子 / 开元棋牌 / 白鹿棋牌 / 王者棋牌 / V88体育 / 小雅直播 …
  跳转目标：84159094.com、59646886.com、44860101.com、29375326.com、30153549.com、88841085.com …
```

也就是说，这个站的商业模式是**盗版影视内容 + 博彩广告联盟变现**。

这带来三个现实问题，你需要自己权衡：

1. **版权风险**：内容本身是未授权的影视资源
2. **广告风险**：播放器会自动轮播博彩广告（`auto_flip.enabled: true`），iOS 客户端里同样会出现
3. **分发风险**：这类 App 无法通过 App Store 审核，只能自签或用企业证书；自签 7 天过期

如果只是自己用，装在自己手机上，技术上都成立。如果要分发给别人，需要另想办法（TestFlight 也会被拒）。
