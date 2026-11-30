import SwiftUI
import AVKit

// MARK: - 播放器控制层（对齐官方播放器布局）
struct PlayerControls: View {
    @ObservedObject var model: PlayerModel
    let title: String
    let onClose: () -> Void

    @State private var scrubbing = false
    @State private var scrubValue: Double = 0
    @State private var showRatePanel = false

    var body: some View {
        VStack(spacing: 0) {
            // 顶部栏
            HStack(spacing: 14) {
                Button(action: onClose) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 19, weight: .semibold))
                        .frame(width: 40, height: 40)
                }
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .background(
                LinearGradient(colors: [.black.opacity(0.65), .clear],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea(edges: .top)
            )

            Spacer()

            // 中央控制
            HStack(spacing: 46) {
                Button { model.seek(to: model.currentTime - 15) } label: {
                    Image(systemName: "gobackward.15")
                        .font(.system(size: 30, weight: .light))
                }
                Button { model.toggle() } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 46))
                }
                Button { model.seek(to: model.currentTime + 15) } label: {
                    Image(systemName: "goforward.15")
                        .font(.system(size: 30, weight: .light))
                }
            }
            .foregroundStyle(.white)

            Spacer()

            // 底部栏
            VStack(spacing: 10) {
                // 进度条
                HStack(spacing: 10) {
                    Text(fmt(scrubbing ? scrubValue : model.currentTime))
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.85))

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.25)).frame(height: 4)
                            Capsule().fill(Theme.accent)
                                .frame(width: max(0, geo.size.width * progressValue), height: 4)
                            Circle().fill(Theme.accent)
                                .frame(width: 12, height: 12)
                                .offset(x: max(0, geo.size.width * progressValue - 6))
                        }
                        .frame(height: 22)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { v in
                                    scrubbing = true
                                    let p = min(max(0, v.location.x / geo.size.width), 1)
                                    scrubValue = p * model.duration
                                }
                                .onEnded { _ in
                                    model.seek(to: scrubValue)
                                    scrubbing = false
                                    model.scheduleHide()
                                }
                        )
                    }
                    .frame(height: 22)

                    Text(fmt(model.duration))
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.85))
                }

                // 功能按钮行
                HStack(spacing: 26) {
                    // 倍速
                    Button {
                        withAnimation { showRatePanel.toggle() }
                        model.scheduleHide()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "speedometer").font(.system(size: 15))
                            Text(PlayerModel.rateLabel(model.rate))
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(.white)
                    }

                    // 画面适应（官方：拉伸/适应/填满）
                    Button { model.cycleGravity() } label: {
                        HStack(spacing: 3) {
                            Image(systemName: gravityIcon).font(.system(size: 15))
                            Text(gravityLabel).font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(.white)
                    }

                    // 画中画
                    Button { togglePiP() } label: {
                        Image(systemName: "pip.enter").font(.system(size: 15))
                            .foregroundStyle(.white)
                    }

                    // AirPlay 投屏
                    AirPlayButton()
                        .frame(width: 26, height: 26)

                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
            .background(
                LinearGradient(colors: [.clear, .black.opacity(0.7)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea(edges: .bottom)
            )

            // 倍速面板
            if showRatePanel {
                RatePanel(current: model.rate) { r in
                    model.setRate(r)
                    withAnimation { showRatePanel = false }
                }
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onTapGesture { model.scheduleHide() }
    }

    private var progressValue: Double {
        guard model.duration > 0 else { return 0 }
        let t = scrubbing ? scrubValue : model.currentTime
        return min(max(0, t / model.duration), 1)
    }

    private var gravityIcon: String {
        switch model.videoGravity {
        case .resizeAspect: return "rectangle.arrowtriangle.2.inward"
        case .resizeAspectFill: return "rectangle.arrowtriangle.2.outward"
        default: return "rectangle.expand.vertical"
        }
    }

    private var gravityLabel: String {
        switch model.videoGravity {
        case .resizeAspect: return "适应"
        case .resizeAspectFill: return "填满"
        default: return "拉伸"
        }
    }

    private func fmt(_ s: Double) -> String {
        guard s.isFinite, s >= 0 else { return "00:00" }
        let t = Int(s)
        let h = t / 3600, m = (t % 3600) / 60, sec = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec)
                     : String(format: "%02d:%02d", m, sec)
    }

    private func togglePiP() {
        // 由 PlayerScreen 的 PiP 控制器接管；这里发通知让上层处理
        NotificationCenter.default.post(name: .togglePiP, object: nil)
    }
}

// MARK: - 倍速面板
private struct RatePanel: View {
    let current: Float
    let onPick: (Float) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(PlayerModel.rates, id: \.self) { r in
                Button { onPick(r) } label: {
                    Text(PlayerModel.rateLabel(r))
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 11).padding(.vertical, 7)
                        .background(
                            Capsule().fill(current == r ? Theme.accent : Color.white.opacity(0.14))
                        )
                        .foregroundStyle(current == r ? Color.black : Color.white)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial.opacity(0.9))
        .clipShape(Capsule())
    }
}

// MARK: - AirPlay 按钮
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .white
        v.activeTintColor = UIColor(Theme.accent)
        v.prioritizesVideoDevices = true
        return v
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

// MARK: - 手势层（官方：左右滑进度、上下滑音量/亮度）
struct PlayerGestureLayer: View {
    @ObservedObject var model: PlayerModel
    @State private var startPoint: CGPoint?
    @State private var mode: Mode = .none
    @State private var baseValue: Double = 0
    @State private var hint: String?

    enum Mode { case none, seek, volume, brightness }

    var body: some View {
        GeometryReader { geo in
            Color.clear
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 12)
                        .onChanged { v in
                            if startPoint == nil {
                                startPoint = v.startLocation
                                let dx = abs(v.translation.width)
                                let dy = abs(v.translation.height)
                                if dx > dy {
                                    mode = .seek
                                    baseValue = model.currentTime
                                } else {
                                    let mid = geo.size.height / 2
                                    mode = v.startLocation.y > mid ? .volume : .brightness
                                    baseValue = mode == .volume
                                        ? Double(VolumeControl.shared.value)
                                        : Double(UIScreen.main.brightness)
                                }
                            }
                            handle(v, size: geo.size)
                        }
                        .onEnded { _ in
                            if mode == .seek { model.seek(to: model.currentTime) }
                            startPoint = nil
                            mode = .none
                            hint = nil
                        }
                )
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        model.showControls.toggle()
                    }
                    if model.showControls { model.scheduleHide() }
                }
        }
    }

    private func handle(_ v: DragGesture.Value, size: CGSize) {
        switch mode {
        case .seek:
            let delta = Double(v.translation.width / size.width) * 120   // 全宽 = 120 秒
            let target = min(max(0, baseValue + delta), max(0, model.duration))
            model.currentTime = target
            hint = "\(Int(target)) 秒"

        case .volume:
            let delta = Double(-v.translation.height / size.height) * 1.2
            let nv = min(max(0, baseValue + delta), 1)
            VolumeControl.shared.set(nv)
            hint = "音量 \(Int(nv * 100))%"

        case .brightness:
            let delta = Double(-v.translation.height / size.height) * 1.2
            let nb = min(max(0, baseValue + delta), 1)
            UIScreen.main.brightness = CGFloat(nb)
            hint = "亮度 \(Int(nb * 100))%"

        case .none: break
        }
    }
}

// MARK: - 系统音量控制
import MediaPlayer
final class VolumeControl {
    static let shared = VolumeControl()
    private let slider = UISlider(frame: .zero)
    var value: Float {
        get { (AVAudioSession.sharedInstance().outputVolume) }
    }
    func set(_ v: Double) {
        // iOS 不允许直接改系统音量，用 MPVolumeView 的滑块兜底
        let mpv = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
        if let s = mpv.subviews.first(where: { $0 is UISlider }) as? UISlider {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
                s.value = Float(v)
                s.sendActions(for: .touchUpInside)
            }
        }
    }
}

extension Notification.Name {
    static let togglePiP = Notification.Name("togglePiP")
}
