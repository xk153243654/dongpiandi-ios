import Foundation

/// 片头 / 片尾标记
///
/// 设计（按用户需求）：
/// - 播放时按「片头」→ 记录当前秒数为片头结束点（下次从这里开始播）
/// - 播放时按「片尾」→ 记录当前秒数为片尾开始点（到这里跳到下一集）
/// - 再按一次同一个按钮 → 取消该标记
/// - 按「剧」记忆，不是按集；同一部剧所有集共用
struct EpisodeMark: Codable, Equatable {
    /// 跳过片头：从第几秒开始播
    var introEnd: Double?
    /// 跳过片尾：播到第几秒结束
    var outroStart: Double?

    var hasAny: Bool { introEnd != nil || outroStart != nil }
}

/// 全部标记的持久化存储（UserDefaults）
@MainActor
final class EpisodeMarkStore: ObservableObject {
    static let shared = EpisodeMarkStore()

    @Published private(set) var marks: [String: EpisodeMark] = [:]

    private let key = "dsh.dongpiandi.episodeMarks.v1"

    init() { load() }

    // MARK: 读取
    func mark(for dramaKey: String) -> EpisodeMark {
        marks[dramaKey] ?? EpisodeMark()
    }

    // MARK: 写入
    func setIntro(_ seconds: Double?, for dramaKey: String) {
        var m = mark(for: dramaKey)
        m.introEnd = seconds
        save(m, for: dramaKey)
    }

    func setOutro(_ seconds: Double?, for dramaKey: String) {
        var m = mark(for: dramaKey)
        m.outroStart = seconds
        save(m, for: dramaKey)
    }

    func clear(for dramaKey: String) {
        marks.removeValue(forKey: dramaKey)
        persist()
    }

    private func save(_ m: EpisodeMark, for dramaKey: String) {
        if m.hasAny { marks[dramaKey] = m } else { marks.removeValue(forKey: dramaKey) }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(marks) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([String: EpisodeMark].self, from: data)
        else { return }
        marks = decoded
    }

    /// 从 URL + 标题推断「剧」的唯一键
    /// 优先用 URL 里的数字 ID（如 /play/12345-1-2），失败则用标题去掉集数
    static func dramaKey(from url: URL?, title: String) -> String {
        if let url = url {
            let path = url.path
            // 匹配路径里的长数字（剧 ID），排除集数段
            let ids = matches(path, pattern: "\\d{3,}")
            if let first = ids.first { return "id:\(first)" }

            // 或用 query 里的 id / vid
            if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let q = comps.queryItems {
                for name in ["id", "vid", "vod_id", "detail"] {
                    if let v = q.first(where: { $0.name == name })?.value, !v.isEmpty {
                        return "q:\(name)=\(v)"
                    }
                }
            }
        }

        // 兜底：标题去掉「第N集」「第N季」等
        var t = title
        for p in ["第\\s*\\d+\\s*[集话期]", "EP?\\d+", "S\\d+E\\d+", "\\[.*?\\]"] {
            t = replace(t, pattern: p, with: "")
        }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return "t:\(t.isEmpty ? "unknown" : t)"
    }

    private static func matches(_ s: String, pattern: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length))
            .map { ns.substring(with: $0.range) }
    }

    private static func replace(_ s: String, pattern: String, with: String) -> String {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return s }
        return re.stringByReplacingMatches(in: s,
                                           range: NSRange(location: 0, length: (s as NSString).length),
                                           withTemplate: with)
    }
}

// MARK: - 时间格式化（播放器与设置页共用）
enum TimeFormat {
    static func clock(_ s: Double) -> String {
        guard s.isFinite, s >= 0 else { return "00:00" }
        let t = Int(s)
        let h = t / 3600, m = (t % 3600) / 60, sec = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec)
                     : String(format: "%02d:%02d", m, sec)
    }
}
