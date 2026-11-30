import SwiftUI
import AVKit
import AVFoundation

/// 原生播放器
struct PlayerScreen: View {
    let url: URL
    let title: String
    let dramaKey: String
    let onClose: () -> Void

    @StateObject private var model = PlayerModel()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            PlayerLayerView(player: model.player)
                .ignoresSafeArea()

            PlayerGestureLayer(model: model)

            if model.showControls {
                PlayerControls(
                    model: model,
                    title: title,
                    onClose: onClose,
                    onSkipIntro: { model.markIntroHere() },
                    onSkipOutro: { model.markOutroHere() },
                    onReplayWeb: { model.requestWebPlayback() }
                )
                .transition(.opacity)
            }

            if model.isBuffering {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.white)
                    .scaleEffect(1.4)
            }

            // 片尾自动跳转提示
            if let tip = model.autoNextTip {
                VStack {
                    Spacer()
                    Text(tip)
                        .font(.system(size: 13, weight: .medium))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())
                        .foregroundStyle(.white)
                        .padding(.bottom, 120)
                    Spacer()
                }
                .transition(.opacity)
            }

            if let err = model.errorMessage {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 40))
                        .foregroundStyle(Theme.accent)
                    Text(err)
                        .font(.system(size: 14))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                    Button("重试") { model.reload() }
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 26).padding(.vertical, 10)
                        .background(Theme.accent)
                        .foregroundStyle(.black)
                        .clipShape(Capsule())
                }
            }
        }
        .statusBarHidden(true)
        .onAppear { model.load(url, title: title, dramaKey: dramaKey) }
        .onDisappear { model.teardown() }
    }
}

// MARK: - AVPlayerLayer 封装
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerUIView {
        let v = PlayerUIView()
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspect
        return v
    }

    func updateUIView(_ ui: PlayerUIView, context: Context) {
        ui.playerLayer.player = player
    }
}

final class PlayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

// MARK: - 播放器状态
@MainActor
final class PlayerModel: ObservableObject {
    let player = AVPlayer()
    @Published var showControls = true
    @Published var isPlaying = false
    @Published var isBuffering = true
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var rate: Float = 1.0
    @Published var videoGravity: AVLayerVideoGravity = .resizeAspect
    @Published var errorMessage: String?

    /// 片头片尾当前标记（驱动按钮态）
    @Published var introEnd: Double?
    @Published var outroStart: Double?
    @Published var autoNextTip: String?

    private var url: URL?
    private var dramaKey: String = ""
    private var timeObserver: Any?
    private var statusObs: NSKeyValueObservation?
    private var rateObs: NSKeyValueObservation?
    private var hideTask: Task<Void, Never>?
    private var endObs: NSObjectProtocol?
    private var didApplyIntro = false
    private var didFireOutro = false
    private var seekBackTask: Task<Void, Never>?

    static let rates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0]

    static func rateLabel(_ r: Float) -> String {
        switch r {
        case 0.5:  return "0.5×"
        case 0.75: return "0.75×"
        case 1.0:  return "标准"
        case 1.25: return "1.25×"
        case 1.5:  return "1.5×"
        case 2.0:  return "2.0×"
        case 3.0:  return "3.0×"
        default:   return String(format: "%.2f×", r)
        }
    }

    // MARK: 加载
    func load(_ url: URL, title: String, dramaKey: String) {
        self.url = url
        self.dramaKey = dramaKey
        errorMessage = nil
        didApplyIntro = false
        didFireOutro = false
        autoNextTip = nil

        // 读已有标记
        let m = EpisodeMarkStore.shared.mark(for: dramaKey)
        introEnd = m.introEnd
        outroStart = m.outroStart

        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 4
        player.replaceCurrentItem(with: item)
        player.automaticallyWaitsToMinimizeStalling = true

        statusObs = item.observe(\.status, options: [.new]) { [weak self] it, _ in
            Task { @MainActor in
                guard let self else { return }
                switch it.status {
                case .readyToPlay:
                    self.duration = it.duration.seconds.isFinite ? it.duration.seconds : 0
                    self.isBuffering = false
                    self.applyIntroIfNeeded()
                    self.play()
                case .failed:
                    self.isBuffering = false
                    self.errorMessage = it.error?.localizedDescription ?? "播放失败"
                default: break
                }
            }
        }

        rateObs = player.observe(\.rate, options: [.new]) { [weak self] p, _ in
            Task { @MainActor in self?.isPlaying = p.rate > 0 }
        }

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main
        ) { [weak self] t in
            Task { @MainActor in
                guard let self else { return }
                self.currentTime = t.seconds
                if self.duration == 0, let d = self.player.currentItem?.duration.seconds, d.isFinite {
                    self.duration = d
                }
                self.checkOutro()
            }
        }

        endObs = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isPlaying = false
                self?.handleEnded()
            }
        }

        scheduleHide()
    }

    /// 应用「跳过片头」：从记录的片头结束点开始
    private func applyIntroIfNeeded() {
        guard !didApplyIntro, let intro = introEnd, intro > 0, intro < duration - 3 else { return }
        didApplyIntro = true
        seek(to: intro)
        autoNextTip = "已跳到片头 \(TimeFormat.clock(intro))"
        clearTipLater()
    }

    /// 检测「跳过片尾」
    private func checkOutro() {
        guard !didFireOutro, let outro = outroStart, outro > 0, duration > 0 else { return }
        guard currentTime >= outro else { return }
        didFireOutro = true
        autoNextTip = "片尾已到，正在播放下一集"
        requestNextEpisode()
        clearTipLater()
    }

    /// 播放结束
    private func handleEnded() {
        if outroStart == nil {
            // 没设片尾：按正常结束处理，也尝试下一集
            autoNextTip = "本集结束，正在播放下一集"
            requestNextEpisode()
            clearTipLater()
        }
    }

    private func clearTipLater() {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            await MainActor.run { self?.autoNextTip = nil }
        }
    }

    // MARK: 片头片尾打点
    /// 按「片头」：记录当前秒数为片头结束点；再按一次取消
    func markIntroHere() {
        if introEnd != nil {
            introEnd = nil
            EpisodeMarkStore.shared.setIntro(nil, for: dramaKey)
            autoNextTip = "已取消片头标记"
        } else {
            let t = currentTime
            introEnd = t
            EpisodeMarkStore.shared.setIntro(t, for: dramaKey)
            autoNextTip = "片头记在 \(TimeFormat.clock(t))"
        }
        clearTipLater()
        scheduleHide()
    }

    /// 按「片尾」：记录当前秒数为片尾开始点；再按一次取消
    func markOutroHere() {
        if outroStart != nil {
            outroStart = nil
            EpisodeMarkStore.shared.setOutro(nil, for: dramaKey)
            autoNextTip = "已取消片尾标记"
        } else {
            let t = currentTime
            outroStart = t
            EpisodeMarkStore.shared.setOutro(t, for: dramaKey)
            didFireOutro = false
            autoNextTip = "片尾记在 \(TimeFormat.clock(t))"
        }
        clearTipLater()
        scheduleHide()
    }

    /// 回到网页播放（用于看弹幕）
    func requestWebPlayback() {
        player.pause()
        NotificationCenter.default.post(name: .requestWebPlayback, object: nil)
    }

    /// 请求播下一集（由 WebContainer 执行网页里的「下一集」）
    func requestNextEpisode() {
        player.pause()
        NotificationCenter.default.post(name: .requestNextEpisode, object: nil)
    }

    // MARK: 播放控制
    func play() {
        player.play()
        player.rate = rate
        isPlaying = true
        if didFireOutro {
            // 片尾已触发过，继续播放时不再重复跳
        }
        scheduleHide()
    }

    func pause() {
        player.pause()
        isPlaying = false
        showControls = true
        hideTask?.cancel()
    }

    func toggle() { isPlaying ? pause() : play() }

    func seek(to seconds: Double) {
        let clamped = max(0, min(seconds, max(0, duration - 0.3)))
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = clamped
    }

    func setRate(_ r: Float) {
        rate = r
        if isPlaying { player.rate = r }
        scheduleHide()
    }

    func cycleGravity() {
        switch videoGravity {
        case .resizeAspect: videoGravity = .resizeAspectFill
        case .resizeAspectFill: videoGravity = .resize
        default: videoGravity = .resizeAspect
        }
    }

    func reload() {
        guard let u = url else { return }
        let k = dramaKey
        teardown(keepUI: true)
        load(u, title: "", dramaKey: k)
    }

    func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.isPlaying else { return }
                withAnimation(.easeOut(duration: 0.2)) { self.showControls = false }
            }
        }
    }

    func teardown(keepUI: Bool = false) {
        hideTask?.cancel()
        seekBackTask?.cancel()
        if let o = timeObserver { player.removeTimeObserver(o); timeObserver = nil }
        if let e = endObs { NotificationCenter.default.removeObserver(e); endObs = nil }
        statusObs?.invalidate(); statusObs = nil
        rateObs?.invalidate(); rateObs = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        if !keepUI {
            isPlaying = false
            isBuffering = true
        }
    }
}

// MARK: - 通知
extension Notification.Name {
    static let requestNextEpisode = Notification.Name("requestNextEpisode")
    static let requestWebPlayback = Notification.Name("requestWebPlayback")
}
