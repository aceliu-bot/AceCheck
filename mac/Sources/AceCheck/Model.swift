import AppKit
import Foundation

enum MediaKind: String, CaseIterable {
    case unknown = ""
    case image, audio, video, subtitle

    static let ordered: [MediaKind] = [.video, .image, .audio, .subtitle]

    var key: String { rawValue }

    var name: String {
        switch self {
        case .image: return L.t("图片", "Image")
        case .audio: return L.t("音频", "Audio")
        case .video: return L.t("视频", "Video")
        case .subtitle: return L.t("字幕", "Subtitle")
        case .unknown: return L.t("未知", "Unknown")
        }
    }

    static func from(key: String?) -> MediaKind {
        guard let k = key else { return .unknown }
        switch k {
        case "image", "图片", "Image": return .image
        case "audio", "音频", "Audio": return .audio
        case "video", "视频", "Video": return .video
        case "subtitle", "字幕", "Subtitle": return .subtitle
        default: return .unknown
        }
    }
}

enum CheckState: Int {
    case pending, none, pass, advice, fail, warn, error

    var text: String {
        switch self {
        case .pending: return L.t("解析中…", "Analyzing…")
        case .none: return L.t("仅查看", "Info only")
        case .pass: return L.t("✔ 合格", "✔ Pass")
        case .advice: return L.t("✔ 合格 · 有建议", "✔ Pass · tips")
        case .fail: return L.t("✘ 不合格", "✘ Fail")
        case .warn: return L.t("⚠ 待确认", "⚠ Review")
        case .error: return L.t("✘ 读取失败", "✘ Read error")
        }
    }

    /// 排序用：问题越严重越靠前
    var rank: Int {
        switch self {
        case .error: return 0
        case .fail: return 1
        case .warn: return 2
        case .advice: return 3
        case .pass: return 4
        case .none: return 5
        case .pending: return 6
        }
    }
}

enum FieldValue: Equatable {
    case num(Double)
    case text(String)

    var double: Double? {
        if case .num(let d) = self { return d }
        if case .text(let s) = self { return Double(s) }
        return nil
    }

    var string: String {
        switch self {
        case .num(let d): return Fields.n(d)
        case .text(let s): return s
        }
    }
}

struct RuleResult: Identifiable {
    let id = UUID()
    var rule: Rule
    var field: FieldDef
    var actual: String = ""
    var expect: String = ""
    var note: String = ""
    /// 0 合格 1 不合格 2 无法判断 3 未达建议值
    var status: Int = 0
}

struct MediaItem: Identifiable {
    let id = UUID()
    var url: URL
    var fileName: String
    var ext: String
    var kind: MediaKind
    var size: Int64 = 0
    var values: [String: FieldValue] = [:]
    /// 扩展信息：只在详情里展示，不参与比对
    var extra: [ExtraItem] = []
    var error: Tx?
    var source: Tx?
    var probed = false
    var state: CheckState = .pending
    var results: [RuleResult] = []
    var issues: String = ""
    // 缩略图（Thumbs.swift）：ffprobe 给出的主视频流 / 自带封面流序号，生成结果
    var videoStream = -1, coverStream = -1
    var thumb: NSImage? = nil
    var thumbSource: String? = nil
    var thumbAt: Double = 0
    var thumbDone = false

    var path: String { url.path }

    init(url: URL) {
        self.url = url
        fileName = url.lastPathComponent
        ext = url.pathExtension.lowercased()
        kind = MediaProbe.kindOf(ext: ext)
        if let a = try? FileManager.default.attributesOfItem(atPath: url.path), let n = a[.size] as? NSNumber {
            size = n.int64Value
        }
    }

    func get(_ key: String) -> FieldValue? { values[key] }
    func num(_ key: String) -> Double? { values[key]?.double }

    // ---- 列表显示 / 排序 ----
    var stateRank: Int { state.rank }
    var sortDuration: Double { num("duration") ?? -1 }
    var sortSize: Int64 { size }
    var sortPixels: Double { (num("width") ?? 0) * (num("height") ?? 0) }
    var sortFps: Double { num("fps") ?? -1 }
    var sortBitrate: Double { num("bitrate") ?? -1 }
    var kindSort: String { kind.rawValue + "." + ext }

    var resolutionText: String {
        guard let w = num("width"), let h = num("height") else { return "" }
        return "\(Int(w))×\(Int(h))"
    }

    var durationText: String {
        guard let d = num("duration") else { return "" }
        return Fields.duration(d)
    }

    var fpsText: String {
        guard let f = num("fps") else { return "" }
        return Fields.n(f)
    }

    var bitrateText: String {
        guard let b = num("bitrate") else { return "" }
        return Fields.bitrate(b)
    }

    var typeText: String { kind.name + " · " + ext.uppercased() }

    var sizeText: String { Fields.size(Double(size) / 1048576.0) }

    var codecText: String {
        var parts: [String] = []
        if case .text(let v)? = get("vcodec") { parts.append(v) }
        if case .text(let a)? = get("acodec") { parts.append(Fields.textValue("acodec", a)) }
        return parts.joined(separator: " / ")
    }
}
