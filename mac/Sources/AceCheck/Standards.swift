import Foundation

// 与 Windows 版 Standards.cs 逻辑一致：字段定义、规则模型、比对引擎、内置预设、标准存储。

enum FieldKind { case number, text, ratio }

struct FieldDef: Identifiable, Hashable {
    let key: String
    let nameZh: String
    let nameEn: String
    let unit: String
    let kind: FieldKind
    let tol: Double
    let exZh: String
    let exEn: String
    let kinds: [MediaKind]

    var id: String { key }
    var name: String { L.t(nameZh, nameEn) }
    var example: String { L.t(exZh, exEn) }
    func applies(to k: MediaKind) -> Bool { kinds.contains(k) }

    static func == (a: FieldDef, b: FieldDef) -> Bool { a.key == b.key }
    func hash(into h: inout Hasher) { h.combine(key) }
}

enum Fields {
    private static let I = MediaKind.image, A = MediaKind.audio, V = MediaKind.video, S = MediaKind.subtitle

    static let all: [FieldDef] = [
        f("format", "格式", "Format", "", .text, 0, "扩展名，如 mp4 或 jpg,png", "Extension, e.g. mp4 or jpg,png", [I, A, V, S]),
        f("size_mb", "文件大小", "File size", "MB", .number, 0.0005, "单位 MB，如 ≤ 5", "In MB, e.g. ≤ 5", [I, A, V, S]),
        f("width", "宽度", "Width", "px", .number, 0, "像素，如 1080 或 720~1080", "Pixels, e.g. 1080 or 720~1080", [I, V]),
        f("height", "高度", "Height", "px", .number, 0, "像素，如 1920", "Pixels, e.g. 1920", [I, V]),
        f("shortside", "短边", "Short side", "px", .number, 0, "宽高中较小值，1080P 即短边 1080", "Smaller of width/height (1080P = 1080)", [I, V]),
        f("aspect", "宽高比", "Aspect ratio", "", .ratio, 0, "如 9:16、16:9、1:1", "e.g. 9:16, 16:9, 1:1", [I, V]),
        f("orientation", "方向", "Orientation", "", .text, 0, "竖屏 / 横屏 / 方形", "portrait / landscape / square", [I, V]),
        f("dpi", "DPI", "DPI", "", .number, 0.05, "如 72 或 ≥ 300", "e.g. 72 or ≥ 300", [I]),
        f("bitdepth", "色深", "Bit depth", "bit", .number, 0, "如 24 或 24,32", "e.g. 24 or 24,32", [I]),
        f("duration", "时长", "Duration", "s", .number, 0.0005, "秒，如 5~180", "Seconds, e.g. 5~180", [A, V, S]),
        f("fps", "帧率", "Frame rate", "fps", .number, 0.05, "如 25 或 23.976,24,25,29.97,30", "e.g. 25 or 23.976,24,25,29.97,30", [V]),
        f("framemode", "帧率模式", "Frame rate mode", "", .text, 0, "CFR（固定）或 VFR（可变）", "CFR (constant) or VFR (variable)", [V]),
        f("bitrate", "总码率", "Total bitrate", "kbps", .number, 0.5, "kbps，如 ≥ 2000", "kbps, e.g. ≥ 2000", [A, V]),
        f("vbitrate", "视频码率", "Video bitrate", "kbps", .number, 0.5, "kbps，3 Mbps = 3000", "kbps, 3 Mbps = 3000", [V]),
        f("abitrate", "音频码率", "Audio bitrate", "kbps", .number, 1, "kbps，如 ≥ 128", "kbps, e.g. ≥ 128", [A, V]),
        f("vcodec", "视频编码", "Video codec", "", .text, 0, "如 H.264,H.265", "e.g. H.264,H.265", [V]),
        f("acodec", "音频编码", "Audio codec", "", .text, 0, "如 AAC,MP3", "e.g. AAC,MP3", [A, V]),
        f("samplerate", "音频采样率", "Audio sample rate", "Hz", .number, 0.5, "Hz，如 ≥ 44100", "Hz, e.g. ≥ 44100", [A, V]),
        f("channels", "声道数", "Channels", "", .number, 0, "1=单声道 2=立体声", "1 = mono, 2 = stereo", [A, V]),
        f("encoding", "文本编码", "Text encoding", "", .text, 0, "如 UTF-8", "e.g. UTF-8", [S]),
        f("cues", "字幕条数", "Cue count", "", .number, 0, "如 ≥ 1", "e.g. ≥ 1", [S]),
    ]

    private static func f(_ key: String, _ zh: String, _ en: String, _ unit: String, _ kind: FieldKind, _ tol: Double,
                          _ exZh: String, _ exEn: String, _ kinds: [MediaKind]) -> FieldDef {
        FieldDef(key: key, nameZh: zh, nameEn: en, unit: unit, kind: kind, tol: tol, exZh: exZh, exEn: exEn, kinds: kinds)
    }

    static func get(_ key: String?) -> FieldDef? {
        guard let key = key else { return nil }
        return all.first { $0.key == key }
    }

    static func byAnyName(_ name: String) -> FieldDef? {
        let n = name.trimmingCharacters(in: .whitespaces)
        return all.first {
            $0.key.caseInsensitiveCompare(n) == .orderedSame || $0.nameZh == n || $0.nameEn.caseInsensitiveCompare(n) == .orderedSame
        }
    }

    static func forKind(_ k: MediaKind) -> [FieldDef] { all.filter { $0.applies(to: k) } }

    static func n(_ v: Double) -> String {
        if v.isNaN || v.isInfinite { return "" }
        let r = (v * 1000).rounded() / 1000
        if r == r.rounded() && abs(r) < 1e15 { return String(Int64(r)) }
        var s = String(format: "%.3f", r)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }

    static func ratioText(_ r: Double) -> String {
        if r <= 0 { return "" }
        let common: [(Int, Int)] = [(9, 16), (16, 9), (1, 1), (3, 4), (4, 3), (2, 3), (3, 2), (4, 5), (5, 4), (21, 9), (9, 21), (2, 1), (1, 2), (3, 1), (1, 3)]
        for c in common where abs(r - Double(c.0) / Double(c.1)) < 1e-6 { return "\(c.0):\(c.1)" }
        for c in common {
            let cr = Double(c.0) / Double(c.1)
            if abs(r - cr) / cr <= 0.01 { return "≈\(c.0):\(c.1)" }
        }
        return n(r)
    }

    static func duration(_ sec: Double) -> String {
        let total = Int(sec)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        var str = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
        if sec < 60 { str += "." + String(Int((sec - Double(total)) * 10)) }
        return str
    }

    static func size(_ mb: Double) -> String {
        if mb < 1 { return n((mb * 1024 * 10).rounded() / 10) + " KB" }
        if mb >= 1024 { return n((mb / 1024 * 100).rounded() / 100) + " GB" }
        return n((mb * 100).rounded() / 100) + " MB"
    }

    static func bitrate(_ kbps: Double) -> String {
        if kbps >= 1000 { return n((kbps / 1000 * 100).rounded() / 100) + " Mbps" }
        return n(kbps) + " kbps"
    }

    static func textValue(_ key: String, _ v: String) -> String {
        switch Checker.canon(v) {
        case "portrait": return L.t("竖屏", "Portrait")
        case "landscape": return L.t("横屏", "Landscape")
        case "square": return L.t("方形", "Square")
        case "cfr": return L.t("固定帧率 (CFR)", "Constant (CFR)")
        case "vfr": return L.t("可变帧率 (VFR)", "Variable (VFR)")
        case "none": return key == "acodec" ? L.t("无音轨", "No audio") : v
        default: return v
        }
    }

    static func display(_ f: FieldDef, _ v: FieldValue?) -> String {
        guard let v = v else { return "—" }
        if f.kind == .text { return textValue(f.key, v.string) }
        guard let d = v.double else { return v.string }
        switch f.key {
        case "aspect": return ratioText(d)
        case "size_mb": return size(d)
        case "duration": return n((d * 100).rounded() / 100) + L.t(" 秒（", " s (") + duration(d) + L.t("）", ")")
        case "channels": return n(d) + (d == 1 ? L.t("（单声道）", " (mono)") : d == 2 ? L.t("（立体声）", " (stereo)") : "")
        case "bitrate", "vbitrate", "abitrate": return n(d) + " kbps"
        case "samplerate": return n(d) + " Hz"
        case "width", "height", "shortside": return n(d) + " px"
        default: return n(d) + (f.unit.isEmpty ? "" : " " + f.unit)
        }
    }
}

// ---------------- 标准模型（JSON 键名与 Windows 版相同，可互相导入导出） ----------------
struct Rule: Codable, Identifiable, Equatable {
    var id = UUID()
    var enabled: Bool = true
    var kind: String = "video"
    var field: String = "format"
    var op: String = Ops.eq
    var value: String = ""
    var level: String = "required"
    var when: String?

    enum CodingKeys: String, CodingKey {
        case enabled = "Enabled", kind = "Kind", field = "Field", op = "Op", value = "Value", level = "Level", when = "When"
    }

    init() {}

    init(_ kind: String, _ field: String, _ op: String, _ value: String) {
        self.kind = kind; self.field = field; self.op = op; self.value = value
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = (try? c.decode(Bool.self, forKey: .enabled)) ?? true
        kind = (try? c.decode(String.self, forKey: .kind)) ?? "video"
        field = (try? c.decode(String.self, forKey: .field)) ?? "format"
        op = (try? c.decode(String.self, forKey: .op)) ?? Ops.eq
        value = (try? c.decode(String.self, forKey: .value)) ?? ""
        level = (try? c.decode(String.self, forKey: .level)) ?? "required"
        when = try? c.decode(String.self, forKey: .when)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(kind, forKey: .kind)
        try c.encode(field, forKey: .field)
        try c.encode(op, forKey: .op)
        try c.encode(value, forKey: .value)
        try c.encode(level, forKey: .level)
        try c.encode(when, forKey: .when)
    }

    func rec() -> Rule { var r = self; r.level = "recommended"; return r }
    func onlyIf(_ w: String) -> Rule { var r = self; r.when = w; return r }
    var recommended: Bool { level == "recommended" }

    static func == (a: Rule, b: Rule) -> Bool {
        a.enabled == b.enabled && a.kind == b.kind && a.field == b.field && a.op == b.op && a.value == b.value &&
            a.level == b.level && (a.when ?? "") == (b.when ?? "")
    }
}

struct Standard: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String = ""
    var description: String = ""
    var presetId: String?
    /// 标准版本号（如 V2.1），用于与 CMS 等外部系统对齐
    var version: String = ""
    /// 标准更新日期（yyyy-MM-dd；目前只有 CMS 预设有，来自内置或 CMS 在线同步）。JSON 键与 Windows 相同
    var updatedAt: String = ""
    var rules: [Rule] = []

    enum CodingKeys: String, CodingKey {
        case name = "Name", description = "Description", presetId = "PresetId", version = "Version", updatedAt = "UpdatedAt", rules = "Rules"
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        description = (try? c.decode(String.self, forKey: .description)) ?? ""
        presetId = try? c.decode(String.self, forKey: .presetId)
        version = (try? c.decode(String.self, forKey: .version)) ?? ""
        updatedAt = (try? c.decode(String.self, forKey: .updatedAt)) ?? ""
        rules = (try? c.decode([Rule].self, forKey: .rules)) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(description, forKey: .description)
        try c.encode(presetId, forKey: .presetId)
        try c.encode(version, forKey: .version)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(rules, forKey: .rules)
    }

    /// 名称 + 版本，如「CMS物料允收标准 V2.1」
    var titleWithVersion: String {
        let v = version.trimmingCharacters(in: .whitespaces)
        return v.isEmpty ? displayName : displayName + " " + v
    }

    /// 标准下拉菜单里显示的名称：CMS 预设带版本号（「CMS物料允收标准 V2.1」），其余只显示名称
    var menuTitle: String { presetId == "cms" ? titleWithVersion : displayName }

    /// 悬停提示：说明 + 更新日期（CMS 预设附来源）
    var toolTip: String {
        var t = displayDescription
        let u = updatedAt.trimmingCharacters(in: .whitespaces)
        if !u.isEmpty { t += (t.isEmpty ? "" : "\n") + L.t("更新于 ", "Updated ") + u + (presetId == "cms" ? "  ·  " + CmsRemote.sourceText : "") }
        return t
    }

    /// 规范版本号：去空格、补 V 前缀
    static func normVersion(_ s: String) -> String {
        var v = s.trimmingCharacters(in: .whitespaces)
        if v.isEmpty { return "" }
        if v.hasPrefix("v") { v = "V" + v.dropFirst() }
        if let f = v.first, f.isNumber { v = "V" + v }
        return v
    }

    var preset: Preset? { Presets.find(presetId) }
    var isPreset: Bool { preset != nil }

    var displayName: String {
        if let p = preset, name == p.nameZh || name == p.nameEn || Presets.renamed[name] != nil { return L.t(p.nameZh, p.nameEn) }
        return name.isEmpty ? L.t("（未命名）", "(Untitled)") : name
    }

    var displayDescription: String {
        if let p = preset, p.isBuiltinDesc(description) { return L.t(p.descZh, p.descEn) }
        return description
    }

    static func == (a: Standard, b: Standard) -> Bool {
        a.name == b.name && a.description == b.description && a.presetId == b.presetId && a.version == b.version && a.updatedAt == b.updatedAt && a.rules == b.rules
    }
}

struct StoreData: Codable {
    var standards: [Standard] = []
    var last: String?
    var presetVersion: Int = 0

    enum CodingKeys: String, CodingKey { case standards = "Standards", last = "Last", presetVersion = "PresetVersion" }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        standards = (try? c.decode([Standard].self, forKey: .standards)) ?? []
        last = try? c.decode(String.self, forKey: .last)
        presetVersion = (try? c.decode(Int.self, forKey: .presetVersion)) ?? 0
    }
}

enum Ops {
    static let eq = "eq", ne = "ne", ge = "ge", le = "le", between = "between", inList = "in", contains = "contains"
    static let all = [eq, ne, ge, le, between, inList, contains]

    static func name(_ op: String) -> String {
        switch op {
        case eq: return L.t("等于", "Equals")
        case ne: return L.t("不等于", "Not equal")
        case ge: return L.t("大于等于", "At least")
        case le: return L.t("小于等于", "At most")
        case between: return L.t("介于", "Between")
        case inList: return L.t("属于其一", "One of")
        case contains: return L.t("包含", "Contains")
        default: return op
        }
    }

    static func fromAny(_ s: String?) -> String {
        guard let s = s else { return eq }
        if all.contains(s) { return s }
        switch s {
        case "等于", "Equals": return eq
        case "不等于", "Not equal": return ne
        case "大于等于", "At least": return ge
        case "小于等于", "At most": return le
        case "介于", "Between": return between
        case "属于其一", "One of": return inList
        case "包含", "Contains": return contains
        default: return eq
        }
    }

    static func symbol(_ op: String) -> String {
        switch op {
        case eq: return "="
        case ne: return "≠"
        case ge: return "≥"
        case le: return "≤"
        case between: return L.t("介于", "in")
        case inList: return L.t("属于", "in")
        case contains: return L.t("包含", "contains")
        default: return op
        }
    }

    static func levelName(_ level: String) -> String {
        level == "recommended" ? L.t("建议", "Recommended") : L.t("必须", "Required")
    }

    static func levelFromAny(_ s: String?) -> String {
        (s == "recommended" || s == "建议" || s == "Recommended") ? "recommended" : "required"
    }
}

struct Condition {
    let field: FieldDef
    let op: String
    let value: String
}

enum Checker {
    private static let listSep: Set<Character> = [",", "，", "、", ";", "；", "/", "|", " "]
    private static let rangeSep: Set<Character> = ["~", "～", "-", "—", ",", "，"]

    static func canon(_ s: String?) -> String {
        guard let s = s else { return "" }
        let k = String(s.trimmingCharacters(in: .whitespaces).lowercased().filter { $0.isLetter || $0.isNumber })
        switch k {
        case "jpeg": return "jpg"
        case "tif": return "tiff"
        case "avc", "avc1", "x264": return "h264"
        case "hevc", "hvc1", "hev1", "x265": return "h265"
        case "竖屏", "竖版", "纵向", "竖", "vertical": return "portrait"
        case "横屏", "横版", "横向", "横", "horizontal": return "landscape"
        case "方形", "正方形", "方": return "square"
        case "固定", "固定帧率", "固定帧率cfr", "constant", "constantcfr": return "cfr"
        case "可变", "可变帧率", "可变帧率vfr", "variable", "variablevfr": return "vfr"
        case "无音轨", "noaudio", "无": return "none"
        case "utf8bom": return "utf8"
        default: return k
        }
    }

    static func parseNum(_ input: String) throws -> Double {
        var s = input.trimmingCharacters(in: .whitespaces)
        while let c = s.first, "≥≤><=".contains(c) { s.removeFirst() }
        s = s.trimmingCharacters(in: .whitespaces)
        var mul = 1.0
        let low = s.lowercased()
        func cut(_ n: Int) { s = String(s.dropLast(n)).trimmingCharacters(in: .whitespaces) }
        if low.hasSuffix("mbps") { mul = 1000; cut(4) }
        else if low.hasSuffix("kbps") { cut(4) }
        else if low.hasSuffix("gb") { mul = 1024; cut(2) }
        else if low.hasSuffix("mb") { cut(2) }
        else if low.hasSuffix("khz") { mul = 1000; cut(3) }
        if let v = Double(s), v.isFinite { return v * mul }
        throw AceError("“\(s)” 不是有效数字", "\"\(s)\" is not a valid number")
    }

    static func parseRatio(_ input: String) throws -> Double {
        let s = input.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "：", with: ":")
        let p = s.split(whereSeparator: { ":/xX×".contains($0) }).map(String.init)
        if p.count == 2 {
            let a = try parseNum(p[0]), b = try parseNum(p[1])
            if b == 0 { throw AceError("宽高比无效", "Invalid aspect ratio") }
            return a / b
        }
        return try parseNum(s)
    }

    static func splitList(_ s: String) -> [String] {
        s.split(whereSeparator: { listSep.contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    // ---------- 适用条件 ----------
    private static let condSyms = [">=", "≥", "<=", "≤", "!=", "≠", "==", "=", ">", "<"]

    static func parseCond(_ input: String?) throws -> Condition? {
        guard let raw = input, !raw.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let s = raw.trimmingCharacters(in: .whitespaces)
        var best: String.Index? = nil
        var sym = ""
        for c in condSyms {
            guard let r = s.range(of: c), r.lowerBound > s.startIndex else { continue }
            if best == nil || r.lowerBound < best! || (r.lowerBound == best! && c.count > sym.count) {
                best = r.lowerBound; sym = c
            }
        }
        guard let b = best else {
            throw AceError("适用条件格式应为：参数 ≥ 值，如 短边 ≥ 1080", "Condition format: field >= value, e.g. shortside >= 1080")
        }
        let fname = String(s[s.startIndex..<b]).trimmingCharacters(in: .whitespaces)
        guard let f = Fields.byAnyName(fname) else {
            throw AceError("适用条件中的参数“\(fname)”无法识别", "Unknown field in condition: \(fname)")
        }
        let v = String(s[s.index(b, offsetBy: sym.count)...]).trimmingCharacters(in: .whitespaces)
        if v.isEmpty { throw AceError("适用条件缺少值", "Condition is missing a value") }
        let op: String
        switch sym {
        case ">=", "≥", ">": op = Ops.ge
        case "<=", "≤", "<": op = Ops.le
        case "!=", "≠": op = Ops.ne
        default:
            if let i = v.firstIndex(where: { $0 == "~" || $0 == "～" }), i > v.startIndex { op = Ops.between }
            else if let i = v.firstIndex(where: { $0 == "," || $0 == "，" }), i > v.startIndex { op = Ops.inList }
            else { op = Ops.eq }
        }
        let cond = Condition(field: f, op: op, value: v)
        _ = try compare(f, f.kind == .text ? .text("x") : .num(1), op, v) // 校验值
        return cond
    }

    private static func condSym(_ op: String) -> String {
        op == Ops.ge ? "≥" : op == Ops.le ? "≤" : op == Ops.ne ? "≠" : "="
    }

    static func condDisplay(_ when: String?) -> String {
        if let c = (try? parseCond(when)) ?? nil { return c.field.name + " " + condSym(c.op) + " " + c.value }
        return when ?? ""
    }

    static func condCanonical(_ when: String?) throws -> String {
        guard let c = try parseCond(when) else { return "" }
        return c.field.key + " " + condSym(c.op) + " " + c.value
    }

    /// 校验规则写法，返回错误描述或 nil。
    static func validate(_ r: Rule) -> String? {
        guard let f = Fields.get(r.field) else { return L.t("未知参数", "Unknown field") }
        if r.value.trimmingCharacters(in: .whitespaces).isEmpty { return L.t("请填写标准值", "Please enter a value") }
        if f.kind == .text && (r.op == Ops.ge || r.op == Ops.le || r.op == Ops.between) {
            return L.t("“\(f.name)”是文本参数，只能使用 等于 / 不等于 / 属于其一 / 包含",
                       "\"\(f.name)\" is text; use Equals / Not equal / One of / Contains")
        }
        if f.kind != .text && r.op == Ops.contains {
            return L.t("“\(f.name)”是数值参数，不能使用 包含", "\"\(f.name)\" is numeric; Contains is not allowed")
        }
        do {
            _ = try compare(f, f.kind == .text ? .text("x") : .num(1), r.op, r.value)
            _ = try parseCond(r.when)
        } catch {
            return errText(error)
        }
        return nil
    }

    static func compare(_ f: FieldDef, _ actual: FieldValue, _ op: String, _ val: String) throws -> Bool {
        if f.kind == .text {
            let a = canon(actual.string)
            switch op {
            case Ops.eq: return a == canon(val)
            case Ops.ne: return a != canon(val)
            case Ops.inList: return splitList(val).contains { canon($0) == a }
            case Ops.contains: return a.contains(canon(val))
            default:
                throw AceError("文本参数不支持条件“\(Ops.name(op))”", "Text fields don't support \"\(Ops.name(op))\"")
            }
        }

        guard let av = actual.double else { throw AceError("数值无效", "Invalid number") }
        let parse: (String) throws -> Double = { s in try (f.kind == .ratio ? parseRatio(s) : parseNum(s)) }
        let tol: (Double) -> Double = { b in f.kind == .ratio ? abs(b) * 0.01 : f.tol + 1e-9 }
        let eq: (Double) -> Bool = { b in abs(av - b) <= tol(b) }
        switch op {
        case Ops.eq: return try eq(parse(val))
        case Ops.ne: return try !eq(parse(val))
        case Ops.ge: let b = try parse(val); return av >= b - tol(b)
        case Ops.le: let b = try parse(val); return av <= b + tol(b)
        case Ops.between:
            let p: [String]
            if f.kind == .ratio {
                p = val.split(whereSeparator: { "~～,，".contains($0) }).map(String.init)
            } else {
                p = val.split(whereSeparator: { rangeSep.contains($0) }).map(String.init)
            }
            if p.count != 2 { throw AceError("“介于”请写成 最小值~最大值，如 24~30", "\"Between\" needs min~max, e.g. 24~30") }
            var lo = try parse(p[0]), hi = try parse(p[1])
            if lo > hi { swap(&lo, &hi) }
            return av >= lo - tol(lo) && av <= hi + tol(hi)
        case Ops.inList:
            let items: [String]
            if f.kind == .ratio {
                items = val.split(whereSeparator: { ",，;；、 ".contains($0) }).map(String.init)
            } else {
                items = splitList(val)
            }
            if items.isEmpty { throw AceError("请填写至少一个值", "Enter at least one value") }
            var hit = false
            for x in items {
                let b = try parse(x)
                if eq(b) { hit = true }
            }
            return hit
        default:
            throw AceError("数值参数不支持条件“\(Ops.name(op))”", "Numeric fields don't support \"\(Ops.name(op))\"")
        }
    }

    static func expectText(_ r: Rule) -> String {
        let f = Fields.get(r.field)
        let unit = (f != nil && !f!.unit.isEmpty && f!.kind == .number) ? " " + f!.unit : ""
        var val = r.value
        if let f = f, f.kind == .text, r.op != Ops.contains {
            val = splitList(r.value).map { Fields.textValue(f.key, $0) }.joined(separator: ", ")
        }
        var s = Ops.symbol(r.op) + " " + val + unit
        if r.recommended { s = L.t("建议 ", "Rec. ") + s }
        if let w = r.when, !w.trimmingCharacters(in: .whitespaces).isEmpty {
            s += L.t("（当 ", " (when ") + condDisplay(w) + L.t("）", ")")
        }
        return s
    }

    static func evaluate(_ m: inout MediaItem, _ s: Standard?) {
        m.results = []
        m.issues = ""
        if !m.probed { m.state = .pending; return }
        let hasData = m.values.count > 2
        if let e = m.error, !hasData { m.state = .error; m.issues = e.text; return }
        guard let s = s else { m.state = .none; m.issues = m.error?.text ?? ""; return }

        let kind = m.kind.key
        var fails: [String] = [], unknown: [String] = [], tips: [String] = []
        for r in s.rules {
            if !r.enabled || r.kind != kind { continue }
            guard let f = Fields.get(r.field), f.applies(to: m.kind) else { continue }
            var rr = RuleResult(rule: r, field: f)
            rr.expect = expectText(r)

            let cond: Condition?
            do { cond = try parseCond(r.when) } catch {
                rr.status = 2
                rr.note = L.t("适用条件有误：", "Invalid condition: ") + errText(error)
                m.results.append(rr)
                unknown.append(f.name + " " + rr.note)
                continue
            }
            if let c = cond {
                guard let cv = m.get(c.field.key) else { continue }
                guard let applies = try? compare(c.field, cv, c.op, c.value), applies else { continue }
            }

            let v = m.get(f.key)
            rr.actual = Fields.display(f, v)
            if let v = v {
                do { rr.status = try compare(f, v, r.op, r.value) ? 0 : (r.recommended ? 3 : 1) } catch {
                    rr.status = 2
                    rr.note = L.t("标准值有误：", "Invalid rule value: ") + errText(error)
                }
            } else {
                rr.status = 2
                rr.note = L.t("无法读取", "Not available")
            }
            m.results.append(rr)
            let desc = f.name + " " + shortActual(f, v) + L.t("（要求 ", " (required ") + Ops.symbol(r.op) + " " + r.value + L.t("）", ")")
            switch rr.status {
            case 1: fails.append(desc)
            case 2: unknown.append(f.name + " " + rr.note)
            case 3: tips.append(f.name + " " + shortActual(f, v) + L.t("（建议 ", " (recommended ") + Ops.symbol(r.op) + " " + r.value + L.t("）", ")"))
            default: break
            }
        }
        if m.results.isEmpty {
            m.state = .none
            m.issues = L.t("当前标准未设置" + m.kind.name + "规则", "No " + m.kind.name.lowercased() + " rules in this standard")
            return
        }
        if !fails.isEmpty { m.state = .fail }
        else if !unknown.isEmpty { m.state = .warn }
        else if !tips.isEmpty { m.state = .advice }
        else { m.state = .pass }
        var all = fails + unknown
        if !tips.isEmpty { all.append(L.t("建议：", "Tip: ") + tips.joined(separator: L.t("；", "; "))) }
        m.issues = all.joined(separator: L.t("；", "; "))
    }

    private static func shortActual(_ f: FieldDef, _ v: FieldValue?) -> String {
        guard let v = v else { return "—" }
        if f.kind == .text { return Fields.textValue(f.key, v.string) }
        let d = v.double ?? 0
        switch f.key {
        case "duration": return Fields.n((d * 100).rounded() / 100) + "s"
        case "size_mb": return Fields.size(d)
        case "aspect": return Fields.ratioText(d)
        case "bitrate", "vbitrate", "abitrate": return Fields.n(d) + "kbps"
        default: return Fields.n(d) + f.unit
        }
    }
}

// ---------------- 预设标准 ----------------
struct Preset {
    let id: String
    let nameZh: String
    let nameEn: String
    let descZh: String
    let descEn: String
    var oldDesc: [String] = []
    /// 预设版本号。修改预设规则时必须同时升版本号：已有数据中版本不同的预设会自动更新为新规则
    var ver: String = "V1.0"
    /// 预设更新日期（可空）；CMS 预设可被 CmsRemote 在线同步替换
    var updated: String? = nil
    var rules: () -> [Rule]

    func isBuiltinDesc(_ d: String) -> Bool { d == descZh || d == descEn || oldDesc.contains(d) }

    func create() -> Standard {
        var s = Standard()
        s.name = L.t(nameZh, nameEn)
        s.description = L.t(descZh, descEn)
        s.presetId = id
        s.version = ver
        s.updatedAt = updated ?? ""
        s.rules = rules()
        return s
    }
}

enum Presets {
    /// 2：首版预设；3：CMS 预设视频编码改为 H.264/H.265 均合格（2026-12-19）；4：CMS 预设改名「CMS物料允收标准」
    static let version = 4

    /// 旧版本的预设名称 → (新中文名, 新英文名) 中对应语言的新名称
    static let renamed: [String: String] = [
        "CMS 物料格式标准": "CMS物料允收标准",
        "CMS Material Spec": "CMS Material Acceptance Standard",
    ]

    /// 当前生效的预设：内置预设，CMS 预设如有在线同步（或缓存）的更新版本则用它替换（见 CmsRemote）
    static var all: [Preset] {
        var a = builtin
        if let o = cmsOverride, let i = a.firstIndex(where: { $0.id == "cms" }) {
            a[i].ver = o.ver
            a[i].updated = o.updated
            let rules = o.rules
            a[i].rules = { rules }
        }
        return a
    }

    /// CmsRemote 设置：在线 / 缓存的 CMS 标准（nil = 用内置）
    static var cmsOverride: (ver: String, updated: String, rules: [Rule])? = nil

    static let builtin: [Preset] = [
        Preset(id: "cms", nameZh: "CMS物料允收标准", nameEn: "CMS Material Acceptance Standard",
               descZh: "短剧视频、封面、海报和字幕的交付要求",
               descEn: "Delivery spec for drama videos, covers, posters & subtitles",
               oldDesc: ["短剧视频、封面、海报和字幕的交付要求（2026-12-17）", "Delivery spec for drama videos, covers, posters & subtitles (2026-12-17)"],
               ver: "V2.1", // 与 CMS 系统上的标准版本对齐（2026-12-19：CMS 原为 V2，同步为 V2.1）；改这里同时改 CmsRemote.builtinMajor/Minor/Date
               updated: CmsRemote.builtinDate,
               rules: {
                   [
                       Rule("video", "format", Ops.eq, "mp4"),
                       Rule("video", "vcodec", Ops.inList, "H.264,H.265"),
                       Rule("video", "aspect", Ops.eq, "9:16"),
                       Rule("video", "width", Ops.ge, "720"),
                       Rule("video", "height", Ops.ge, "1280"),
                       Rule("video", "size_mb", Ops.le, "2048"),
                       Rule("video", "fps", Ops.inList, "23.976,24,25,29.97,30"),
                       Rule("video", "framemode", Ops.eq, "CFR"),
                       Rule("video", "vbitrate", Ops.ge, "3000").onlyIf("shortside ≥ 1080"),
                       Rule("video", "vbitrate", Ops.ge, "8000").rec().onlyIf("shortside ≥ 1080"),
                       Rule("video", "vbitrate", Ops.ge, "1500").onlyIf("shortside = 720~1079"),
                       Rule("video", "vbitrate", Ops.ge, "5000").rec().onlyIf("shortside = 720~1079"),
                       Rule("video", "acodec", Ops.eq, "AAC"),
                       Rule("video", "samplerate", Ops.ge, "44100"),
                       Rule("video", "abitrate", Ops.ge, "128"),
                       Rule("image", "format", Ops.inList, "jpg,png,webp"),
                       Rule("image", "size_mb", Ops.le, "10"),
                       Rule("image", "aspect", Ops.inList, "9:16,3:4,1:1,16:9"),
                       Rule("image", "width", Ops.ge, "720").onlyIf("aspect = 9:16"),
                       Rule("image", "height", Ops.ge, "1280").onlyIf("aspect = 9:16"),
                       Rule("image", "width", Ops.ge, "1080").rec().onlyIf("aspect = 9:16"),
                       Rule("image", "width", Ops.ge, "1080").onlyIf("aspect = 3:4"),
                       Rule("image", "height", Ops.ge, "1440").onlyIf("aspect = 3:4"),
                       Rule("image", "width", Ops.ge, "1080").onlyIf("aspect = 1:1"),
                       Rule("image", "height", Ops.ge, "1080").onlyIf("aspect = 1:1"),
                       Rule("image", "width", Ops.ge, "1920").onlyIf("aspect = 16:9"),
                       Rule("image", "height", Ops.ge, "1080").onlyIf("aspect = 16:9"),
                       Rule("audio", "acodec", Ops.eq, "AAC"),
                       Rule("audio", "samplerate", Ops.ge, "44100"),
                       Rule("audio", "abitrate", Ops.ge, "128"),
                       Rule("subtitle", "format", Ops.inList, "srt,vtt"),
                       Rule("subtitle", "encoding", Ops.inList, "UTF-8,ASCII"),
                       Rule("subtitle", "size_mb", Ops.le, "5"),
                       Rule("subtitle", "cues", Ops.ge, "1"),
                   ]
               }),
        Preset(id: "v916", nameZh: "竖版素材标准（9:16）", nameEn: "Vertical Assets (9:16)",
               descZh: "适用于竖屏成片、封面图与配乐素材，可按需修改", descEn: "For vertical videos, covers and music; edit as needed",
               oldDesc: ["适用于竖屏短剧成片、封面图与配乐素材，可按实际需求修改"],
               rules: {
                   [
                       Rule("video", "format", Ops.inList, "mp4,mov"),
                       Rule("video", "width", Ops.eq, "1080"),
                       Rule("video", "height", Ops.eq, "1920"),
                       Rule("video", "fps", Ops.between, "24~30"),
                       Rule("video", "vcodec", Ops.inList, "H.264,H.265"),
                       Rule("video", "bitrate", Ops.ge, "2000"),
                       Rule("video", "acodec", Ops.inList, "AAC,MP3"),
                       Rule("video", "samplerate", Ops.inList, "44100,48000"),
                       Rule("video", "size_mb", Ops.le, "1024"),
                       Rule("image", "format", Ops.inList, "jpg,png"),
                       Rule("image", "aspect", Ops.eq, "9:16"),
                       Rule("image", "width", Ops.ge, "720"),
                       Rule("image", "size_mb", Ops.le, "5"),
                       Rule("audio", "format", Ops.inList, "mp3,wav,m4a,aac"),
                       Rule("audio", "samplerate", Ops.inList, "44100,48000"),
                       Rule("audio", "channels", Ops.eq, "2"),
                       Rule("audio", "bitrate", Ops.ge, "128"),
                   ]
               }),
        Preset(id: "h169", nameZh: "横版素材标准（16:9）", nameEn: "Horizontal Assets (16:9)",
               descZh: "适用于横屏预告片、宣传图等素材", descEn: "For horizontal trailers and promo images",
               rules: {
                   [
                       Rule("video", "format", Ops.inList, "mp4,mov"),
                       Rule("video", "width", Ops.eq, "1920"),
                       Rule("video", "height", Ops.eq, "1080"),
                       Rule("video", "fps", Ops.between, "24~60"),
                       Rule("video", "vcodec", Ops.eq, "H.264"),
                       Rule("video", "bitrate", Ops.ge, "3000"),
                       Rule("image", "format", Ops.inList, "jpg,png"),
                       Rule("image", "aspect", Ops.eq, "16:9"),
                       Rule("image", "width", Ops.ge, "1280"),
                       Rule("image", "size_mb", Ops.le, "5"),
                   ]
               }),
    ]

    static func find(_ id: String?) -> Preset? {
        guard let id = id else { return nil }
        return all.first { $0.id == id }
    }
}

// ---------------- 存储：~/Library/Application Support/AceCheck/standards.json ----------------
enum StandardStore {
    static var dir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("AceCheck", isDirectory: true)
    }

    static var file: URL { dir.appendingPathComponent("standards.json") }

    static func load() -> StoreData {
        if let data = try? Data(contentsOf: file), var d = try? JSONDecoder().decode(StoreData.self, from: data) {
            if migrate(&d) { save(d) }
            return d
        }
        // 文件存在但读不出来：先备份，避免用户自建标准被预设覆盖丢失
        if FileManager.default.fileExists(atPath: file.path) {
            let df = DateFormatter()
            df.dateFormat = "yyyyMMddHHmmss"
            let bak = dir.appendingPathComponent("standards.json.bad_" + df.string(from: Date()))
            try? FileManager.default.copyItem(at: file, to: bak)
        }
        var d = StoreData()
        d.standards = Presets.all.map { $0.create() }
        d.presetVersion = Presets.version
        d.last = d.standards.first?.name
        save(d)
        return d
    }

    static func migrate(_ d: inout StoreData) -> Bool {
        var changed = false
        for i in d.standards.indices {
            for j in d.standards[i].rules.indices {
                if normalize(&d.standards[i].rules[j]) { changed = true }
            }
        }
        if d.presetVersion < 2 {
            for p in Presets.all where !d.standards.contains(where: { $0.presetId == p.id }) {
                if p.id == "cms" { d.standards.insert(p.create(), at: 0) } else { d.standards.append(p.create()) }
            }
        }
        if d.presetVersion < 3 {
            // CMS 预设：视频编码「等于 H.264」→「属于其一 H.264,H.265」（预设不能被用户覆盖，只改仍是旧默认值的那条）
            for i in d.standards.indices where d.standards[i].presetId == "cms" {
                for j in d.standards[i].rules.indices {
                    let r = d.standards[i].rules[j]
                    if r.kind == "video" && r.field == "vcodec" && r.op == Ops.eq &&
                        r.value.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare("H.264") == .orderedSame {
                        d.standards[i].rules[j].op = Ops.inList
                        d.standards[i].rules[j].value = "H.264,H.265"
                    }
                }
            }
        }
        if d.presetVersion < 4 {
            // 预设改名：仍是旧默认名称的预设改为新名称，「上次使用的标准」同步
            for i in d.standards.indices where d.standards[i].presetId != nil {
                guard let nn = Presets.renamed[d.standards[i].name] else { continue }
                if d.standards.contains(where: { $0.name == nn }) { continue }
                if d.last == d.standards[i].name { d.last = nn }
                d.standards[i].name = nn
            }
        }
        // 预设版本对齐（每次加载都检查）：版本号与内置预设不同 → 规则更新为内置规则（预设不能被用户覆盖保存）
        if syncPresets(&d) { changed = true }
        if d.presetVersion < Presets.version {
            d.presetVersion = Presets.version
            changed = true
        }
        return changed
    }

    /// 预设版本对齐：版本号不同 → 换成预设当前规则（内置或 CMS 在线同步的）；同时同步更新日期。返回是否有改动
    static func syncPresets(_ d: inout StoreData) -> Bool {
        var changed = false
        for i in d.standards.indices {
            guard let p = d.standards[i].preset else { continue }
            if d.standards[i].version != p.ver {
                d.standards[i].rules = p.rules()
                d.standards[i].version = p.ver
                changed = true
            }
            let u = p.updated ?? ""
            if d.standards[i].updatedAt != u { d.standards[i].updatedAt = u; changed = true }
        }
        return changed
    }

    @discardableResult
    static func normalize(_ r: inout Rule) -> Bool {
        var c = false
        let k = MediaKind.from(key: r.kind)
        let kk = k == .unknown ? "video" : k.key
        if r.kind != kk { r.kind = kk; c = true }
        let op = Ops.fromAny(r.op)
        if r.op != op { r.op = op; c = true }
        let lv = Ops.levelFromAny(r.level)
        if r.level != lv { r.level = lv; c = true }
        return c
    }

    static func save(_ d: StoreData) {
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted]
            try enc.encode(d).write(to: file, options: .atomic)
        } catch {
            NSLog("AceCheck: save standards failed: \(error)")
        }
    }

    static func export(_ list: [Standard], to url: URL) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        try enc.encode(list).write(to: url, options: .atomic)
    }

    static func importFile(_ url: URL) throws -> [Standard] {
        var data = try Data(contentsOf: url)
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { data = data.dropFirst(3) }
        let dec = JSONDecoder()
        var list: [Standard]
        if let l = try? dec.decode([Standard].self, from: data) { list = l }
        else if let s = try? dec.decode(StoreData.self, from: data), !s.standards.isEmpty { list = s.standards }
        else if let one = try? dec.decode(Standard.self, from: data) { list = [one] }
        else { throw AceError("文件不是有效的标准文件（JSON）", "Not a valid standards file (JSON)") }
        list = list.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        for i in list.indices {
            list[i].id = UUID()
            for j in list[i].rules.indices { normalize(&list[i].rules[j]) }
        }
        return list
    }
}
