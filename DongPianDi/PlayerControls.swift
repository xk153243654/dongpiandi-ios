import SwiftUI
import AVKit
import MediaPlayer

// MARK: - 播放器控制层
struct PlayerControls: View {
    @ObservedObject var model: PlayerModel
    let title: String
    let onClose: () -> Void
    let onSkipIntro: () -> Void
    let onSkipOutro: () -> Void
    let onReplayWeb: () -> Void

    @State private var scrubbing = false
    @State private var scrubValue: Double = 0
    @State private var showRatePanel = false

    var body: some View {
        VStack(spacing: 0) {
            // 顶部
            HStack(spacing: 12) {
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

            // 中央
            HStack(spacing: 46) {
                Button { model.seek(to: model.currentTime - 15) } label: {
                    Image(systemName: "gobackward.15").font(.system(size: 29, weight: .light))
                }
                Button { model.toggle() } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 46))
                }
                Button { model.seek(to: model.currentTime + 15) } label: {
                    Image(systemName: "goforward.15").font(.system(size: 29, weight: .light))
                }
            }
            .foregroundStyle(.white)

            Spacer()

            VStack(spacing: 10) {
                // 进度条
                HStack(spacing: 10) {
                    Text(TimeFormat.clock(scrubbing ? scrubValue : model.currentTime))
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.85))

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.25)).frame(height: 4)

                            // 片头/片尾区间标记
                            if let o = model.outroStart, model.duration > 0 {
                                let x = geo.size.width * min(1, max(0, o / model.duration))
                                Rectangle().fill(Color.red.opacity(0.55))
                                    .frame(width: 2, height: 12)
                                    .offset(x: x - 1)
                            }
                            if let i = model.introEnd, model.duration > 0 {
                                let x = geo.size.width * min(1, max(0, i / model.duration))
                                Rectangle().fill(Theme.accent.opacity(0.8))
                                    .frame(width: 2, height: 12)
                                    .offset(x: x - 1)
                            }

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

                    Text(TimeFormat.clock(model.duration))
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.85))
                }

                // 第一行：片头 / 片尾 —— 固定不滚动，保证永远可见
                HStack(spacing: 10) {
                    markButton(
                        label: "片头",
                        value: model.introEnd,
                        activeColor: Theme.accent,
                        action: onSkipIntro
                    )
                    markButton(
                        label: "片尾",
                        value: model.outroStart,
                        activeColor: .red,
                        action: onSkipOutro
                    )
                    Spacer(minLength: 0)
                    Text(model.introEnd == nil && model.outroStart == nil
                         ? "播到位置点一下即可记录"
                         : "下次自动跳过")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .frame(height: 32)

                // 第二行：倍速 / 画面 / 网页弹幕 / PiP / AirPlay
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        pill(
                            icon: "speedometer",
                            text: PlayerModel.rateLabel(model.rate)
                        ) {
                            withAnimation { showRatePanel.toggle() }
                            model.scheduleHide()
                        }

                        pill(icon: gravityIcon, text: gravityLabel) {
                            model.cycleGravity()
                        }

                        pill(icon: "captions.bubble", text: "弹幕") {
                            onReplayWeb()
                        }

                        Button { togglePiP() } label: {
                            Image(systemName: "pip.enter")
                                .font(.system(size: 15))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .background(Capsule().fill(.white.opacity(0.12)))
                        }

                        AirPlayButton()
                            .frame(width: 28, height: 28)
                    }
                }
                .frame(height: 34)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
            .background(
                LinearGradient(colors: [.clear, .black.opacity(0.72)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea(edges: .bottom)
            )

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

    // 片头/片尾按钮（带已记录时间显示）
    private func markButton(label: String, value: Double?, activeColor: Color,
                            action: @escaping () -> Void) -> some View {
        let active = value != nil
        return Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: active ? "checkmark.circle.fill" : "circle.dashed")
                    .font(.system(size: 12, weight: .semibold))
                Text(active ? "\(label) \(TimeFormat.clock(value!))" : label)
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Capsule().fill(active ? activeColor.opacity(0.28) : Color.white.opacity(0.12)))
            .overlay(Capsule().stroke(active ? activeColor.opacity(0.85) : .clear, lineWidth: 1))
            .foregroundStyle(active ? activeColor : .white)
        }
    }

    private func pill(icon: String, text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 12))
                Text(text).font(.system(size: 12, weight: .medium))
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Capsule().fill(.white.opacity(0.12)))
            .foregroundStyle(.white)
        }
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

    private func togglePiP() {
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

// MARK: - AirPlay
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

// MARK: - 手势层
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
            let delta = Double(v.translation.width / size.width) * 120
            let target = min(max(0, baseValue + delta), max(0, model.duration))
            model.currentTime = target
            hint = TimeFormat.clock(target)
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

// MARK: - 音量
final class VolumeControl {
    static let shared = VolumeControl()
    var value: Float { AVAudioSession.sharedInstance().outputVolume }
    func set(_ v: Double) {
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
