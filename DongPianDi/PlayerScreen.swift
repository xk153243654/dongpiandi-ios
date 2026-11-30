import SwiftUI
import AVKit
import AVFoundation

/// 原生播放器：对齐官方 App 的 NativePortrait/LandscapePlayerActivity
struct PlayerScreen: View {
    let url: URL
    let title: String
    let onClose: () -> Void

    @StateObject private var model = PlayerModel()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            PlayerLayerView(player: model.player)
                .ignoresSafeArea()

            // 手势层
            PlayerGestureLayer(model: model)

            // 控制层
            if model.showControls {
                PlayerControls(model: model, title: title, onClose: onClose)
                    .transition(.opacity)
            }

            // 加载与错误
            if model.isBuffering {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.white)
                    .scaleEffect(1.4)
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
        .onAppear { model.load(url, title: title) }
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

    private var url: URL?
    private var timeObserver: Any?
    private var statusObs: NSKeyValueObservation?
    private var rateObs: NSKeyValueObservation?
    private var hideTask: Task<Void, Never>?
    private var endObs: NSObjectProtocol?

    /// 官方 App 的倍速档位：极慢 / 较慢 / 标准 / 较快 / 极快 / 极快+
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

    func load(_ url: URL, title: String) {
        self.url = url
        errorMessage = nil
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
            }
        }

        endObs = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.isPlaying = false }
        }

        scheduleHide()
    }

    func play() {
        player.play()
        player.rate = rate
        isPlaying = true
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
        let t = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player.seek(to: t, toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = seconds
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
        teardown(keepUI: true)
        load(u, title: "")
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
