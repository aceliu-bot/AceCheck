import Foundation

/// 从公开文件解析出的一份 CMS物料允收标准
struct CmsStd {
    var major = 0, minor = 0
    var version = ""
    var updatedAt = ""
    var note = ""
    var changesZh: [String] = []
    var changesEn: [String] = []
    var rules: [Rule] = []
    var json = Data()
    /// 更新日期（取 updatedAt 的日期部分，按 CMS 写入时的时区）
    var date: String { updatedAt.count >= 10 ? String(updatedAt.prefix(10)) : updatedAt }
}

/// CMS物料允收标准在线同步（与 Windows 版 CmsRemote.cs 逻辑一致）：
/// CMS 线的本机计划任务把标准推到公开仓库 standards/cms-standard.json；启动和「检查更新」时读取，
/// 按 major.minor 比较，比当前新才替换内置 CMS 预设，并缓存到 ~/Library/Application Support/AceCheck/cms-standard.json。
/// 离线/请求失败用缓存，没有缓存用内置值。schema 不对或 schemaVersion > 1 的文件忽略（以后只会加字段，不会改名）。
enum CmsRemote {
    static let schema = "cms-acceptance-standard"
    static let schemaVersion = 1
    static let urls = [
        "https://aceliu-bot.github.io/AceCheck/standards/cms-standard.json",
        "https://raw.githubusercontent.com/aceliu-bot/AceCheck/main/standards/cms-standard.json",
    ]
    /// 内置 CMS 预设的版本与日期（改内置规则时同步改 Presets 里的 ver 和这里）
    static let builtinMajor = 2, builtinMinor = 1
    static let builtinDate = "2026-12-19"

    /// 当前生效的版本与来源：builtin / cache / online
    static var curMajor = builtinMajor, curMinor = builtinMinor
    static var source = "builtin"
    static var lastError: String?

    static var cacheFile: URL { StandardStore.dir.appendingPathComponent("cms-standard.json") }

    static var sourceText: String {
        switch source {
        case "online": return L.t("CMS 在线同步", "synced from CMS")
        case "cache": return L.t("CMS 同步（本地缓存）", "synced from CMS (cached)")
        default: return L.t("内置", "built-in")
        }
    }

    // ------------------------------------------------------------------ 解析
    private static func obj(_ o: Any?) -> [String: Any]? { o as? [String: Any] }
    private static func str(_ o: Any?) -> String? {
        if let s = o as? String { return s }
        if let n = o as? NSNumber, !isBool(n) { return n.stringValue }
        return nil
    }
    private static func isBool(_ n: NSNumber) -> Bool { CFGetTypeID(n) == CFBooleanGetTypeID() }
    private static func num(_ o: Any?) -> Double? {
        guard let n = o as? NSNumber, !isBool(n) else { return nil }
        return n.doubleValue
    }
    private static func int(_ o: Any?) -> Int? {
        guard let d = num(o), d == d.rounded() else { return nil }
        return Int(d)
    }
    private static func bool(_ o: Any?) -> Bool { (o as? NSNumber).map { isBool($0) && $0.boolValue } ?? false }
    private static func n(_ d: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = 3
        f.usesGroupingSeparator = false
        return f.string(from: NSNumber(value: d)) ?? String(d)
    }
    private static func strList(_ o: Any?, _ map: (String) -> String) -> [String] {
        ((o as? [Any]) ?? []).compactMap { str($0) }.map(map)
    }
    private static func lower(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces).lowercased() }

    private static func codec(_ c: String) -> String {
        let k = c.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: ".", with: "").replacingOccurrences(of: "-", with: "")
        switch k {
        case "h264", "avc", "avc1": return "H.264"
        case "h265", "hevc", "hvc1", "hev1": return "H.265"
        case "aac": return "AAC"
        default: return c.trimmingCharacters(in: .whitespaces).uppercased()
        }
    }

    /// 一个值 → 等于；多个值 → 属于其一
    private static func oneOf(_ kind: String, _ field: String, _ vals: [String]) -> Rule? {
        var seen = Set<String>()
        let v = vals.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        if v.isEmpty { return nil }
        return v.count == 1 ? Rule(kind, field, Ops.eq, v[0]) : Rule(kind, field, Ops.inList, v.joined(separator: ","))
    }

    /// 解析公开文件；不是本程序认识的文件（schema 不对、schemaVersion > 1、缺版本号）返回 nil
    static func parse(_ data: Data) -> CmsStd? {
        guard let root = obj(try? JSONSerialization.jsonObject(with: data)),
              str(root["schema"]) == schema,
              let sv = int(root["schemaVersion"]), sv <= schemaVersion,
              let ma = int(root["major"]), let mi = int(root["minor"]),
              let rules = obj(root["rules"]) else { return nil }
        var c = CmsStd()
        c.major = ma; c.minor = mi; c.json = data
        c.updatedAt = str(root["updatedAt"]) ?? ""
        c.note = str(root["note"]) ?? ""
        c.version = Standard.normVersion(str(root["version"]) ?? "")
        if c.version.isEmpty { c.version = "V\(ma).\(mi)" }
        if let ch = obj(root["changes"]) {
            c.changesZh = strList(ch["zh"]) { $0 }
            c.changesEn = strList(ch["en"]) { $0 }
        }
        c.rules = buildRules(rules)
        return c.rules.isEmpty ? nil : c
    }

    private static func isAudioField(_ f: String) -> Bool { f == "acodec" || f == "samplerate" || f == "abitrate" }

    private static func audioRules(_ kind: String, _ a: [String: Any]) -> [Rule] {
        var l: [Rule] = []
        if let r = oneOf(kind, "acodec", strList(a["codecs"], codec)) { l.append(r) }
        if let d = num(a["minSampleRateHz"]) { l.append(Rule(kind, "samplerate", Ops.ge, n(d))) }
        if let d = num(a["minBitrateKbps"]) { l.append(Rule(kind, "abitrate", Ops.ge, n(d))) }
        return l
    }

    /// 公开文件的 rules → AceCheck 规则（顺序与内置预设一致）；某一类缺失时沿用内置规则
    private static func buildRules(_ r: [String: Any]) -> [Rule] {
        let builtin = Presets.builtin.first { $0.id == "cms" }?.rules() ?? []
        var list: [Rule] = []
        func add(_ x: Rule?) { if let x = x { list.append(x) } }

        // ---- 视频（含音轨要求）----
        let a = obj(r["audio"])
        if let v = obj(r["video"]) {
            add(oneOf("video", "format", strList(v["container"], lower)))
            add(oneOf("video", "vcodec", strList(v["codecs"], codec)))
            if let asp = str(v["aspect"])?.trimmingCharacters(in: .whitespaces), !asp.isEmpty { add(Rule("video", "aspect", Ops.eq, asp)) }
            if let d = num(v["minWidth"]) { add(Rule("video", "width", Ops.ge, n(d))) }
            if let d = num(v["minHeight"]) { add(Rule("video", "height", Ops.ge, n(d))) }
            if bool(v["hdRequired"]), let hd = obj(v["hdMin"]) {
                if let d = num(hd["width"]) { add(Rule("video", "width", Ops.ge, n(d))) }
                if let d = num(hd["height"]) { add(Rule("video", "height", Ops.ge, n(d))) }
            }
            if let d = num(v["maxSizeMB"]) { add(Rule("video", "size_mb", Ops.le, n(d))) }
            let fs = ((v["frameRates"] as? [Any]) ?? []).compactMap { num($0) }.map { n($0) }
            if !fs.isEmpty { add(Rule("video", "fps", Ops.inList, fs.joined(separator: ","))) }
            if let fm = str(v["frameRateMode"])?.trimmingCharacters(in: .whitespaces), !fm.isEmpty { add(Rule("video", "framemode", Ops.eq, fm.uppercased())) }
            if let br = obj(v["bitrateKbps"]) {
                let edge = Int(num(v["bitrate1080pMinShortEdge"]) ?? 1080)
                let hi = obj(br["1080p"]), lo = obj(br["720p"])
                let hiWhen = "shortside ≥ \(edge)", loWhen = "shortside = 720~\(edge - 1)"
                if let d = num(hi?["min"]) { add(Rule("video", "vbitrate", Ops.ge, n(d)).onlyIf(hiWhen)) }
                if let d = num(hi?["recommended"]) { add(Rule("video", "vbitrate", Ops.ge, n(d)).rec().onlyIf(hiWhen)) }
                if let d = num(lo?["min"]) { add(Rule("video", "vbitrate", Ops.ge, n(d)).onlyIf(loWhen)) }
                if let d = num(lo?["recommended"]) { add(Rule("video", "vbitrate", Ops.ge, n(d)).rec().onlyIf(loWhen)) }
            }
        } else {
            list += builtin.filter { $0.kind == "video" && !isAudioField($0.field) }
        }
        if let a = a { list += audioRules("video", a) } else { list += builtin.filter { $0.kind == "video" && isAudioField($0.field) } }

        // ---- 图片 ----
        if let im = obj(r["image"]) {
            add(oneOf("image", "format", strList(im["formats"], lower)))
            if let d = num(im["maxSizeMB"]) { add(Rule("image", "size_mb", Ops.le, n(d))) }
            let covers: [(asp: String, w: Double, h: Double)] = ((im["covers"] as? [Any]) ?? []).compactMap { (o: Any) -> (asp: String, w: Double, h: Double)? in
                guard let c = obj(o), let asp = str(c["aspect"])?.trimmingCharacters(in: .whitespaces), !asp.isEmpty,
                      let w = num(c["minWidth"]), let h = num(c["minHeight"]) else { return nil }
                return (asp, w, h)
            }
            var aspects: [String] = []
            for c in covers where !aspects.contains(c.asp) { aspects.append(c.asp) }
            if !aspects.isEmpty { add(oneOf("image", "aspect", aspects)) }
            for asp in aspects {
                let cs = covers.filter { $0.asp == asp }
                let minW = cs.map { $0.w }.min() ?? 0, minH = cs.map { $0.h }.min() ?? 0, maxW = cs.map { $0.w }.max() ?? 0
                let when = "aspect = " + asp
                add(Rule("image", "width", Ops.ge, n(minW)).onlyIf(when))
                add(Rule("image", "height", Ops.ge, n(minH)).onlyIf(when))
                // 同一比例有多种用途（9:16 竖版封面 1080×1920 / 每集封面 720×1280）：按最低要求判定，较高要求作为建议
                if maxW > minW { add(Rule("image", "width", Ops.ge, n(maxW)).rec().onlyIf(when)) }
            }
        } else {
            list += builtin.filter { $0.kind == "image" }
        }

        // ---- 音频文件 ----
        if let a = a { list += audioRules("audio", a) } else { list += builtin.filter { $0.kind == "audio" } }

        // ---- 字幕 ----
        if let sb = obj(r["subtitle"]) {
            add(oneOf("subtitle", "format", strList(sb["formats"], lower)))
            if let enc = str(sb["encoding"])?.trimmingCharacters(in: .whitespaces), !enc.isEmpty {
                let e = enc.uppercased().replacingOccurrences(of: "UTF8", with: "UTF-8")
                // 纯 ASCII 文件也是合法的 UTF-8
                add(e == "UTF-8" ? Rule("subtitle", "encoding", Ops.inList, "UTF-8,ASCII") : Rule("subtitle", "encoding", Ops.eq, e))
            }
            if let d = num(sb["maxSizeMB"]) { add(Rule("subtitle", "size_mb", Ops.le, n(d))) }
            add(Rule("subtitle", "cues", Ops.ge, "1"))
        } else {
            list += builtin.filter { $0.kind == "subtitle" }
        }
        return list
    }

    // ------------------------------------------------------------------ 应用 / 缓存
    private static func notOlder(_ c: CmsStd, _ ma: Int, _ mi: Int) -> Bool { c.major > ma || (c.major == ma && c.minor >= mi) }
    private static func newer(_ c: CmsStd, _ ma: Int, _ mi: Int) -> Bool { c.major > ma || (c.major == ma && c.minor > mi) }

    private static func apply(_ c: CmsStd, _ src: String) {
        Presets.cmsOverride = (ver: c.version, updated: c.date.isEmpty ? builtinDate : c.date, rules: c.rules)
        curMajor = c.major; curMinor = c.minor
        source = src
    }

    /// 启动时（读 standards.json 之前）调用：缓存版本不低于内置 → 用缓存
    static func applyCache() {
        guard let data = try? Data(contentsOf: cacheFile), let c = parse(data), notOlder(c, builtinMajor, builtinMinor) else { return }
        apply(c, "cache")
    }

    /// 依次尝试各地址，返回第一份有效的标准；都失败返回 nil 并记录 lastError
    static func fetch() async -> CmsStd? {
        var list = urls
        if let u = ProcessInfo.processInfo.environment["ACECHECK_CMS_URL"], !u.isEmpty { list = [u] } // 测试用
        var err: String?
        for s in list {
            guard var comps = URLComponents(string: s) else { continue }
            if comps.scheme != "file" {
                comps.queryItems = (comps.queryItems ?? []) + [URLQueryItem(name: "t", value: String(Int(Date().timeIntervalSince1970)))] // 绕过 CDN 缓存
            }
            guard let url = comps.url else { continue }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 10)
            req.setValue("AceCheck-Mac", forHTTPHeaderField: "User-Agent")
            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                if let h = resp as? HTTPURLResponse, h.statusCode != 200 { err = "HTTP \(h.statusCode)"; continue }
                if let c = parse(data) { lastError = nil; return c }
                err = L.t("文件格式不支持", "unsupported file format")
            } catch {
                err = error.localizedDescription
            }
        }
        lastError = err
        return nil
    }

    /// 在线结果不比当前旧 → 写缓存；比当前新 → 替换并返回 true
    static func accept(_ c: CmsStd?) -> Bool {
        guard let c = c, notOlder(c, curMajor, curMinor) else { return false }
        let isNewer = newer(c, curMajor, curMinor)
        try? FileManager.default.createDirectory(at: StandardStore.dir, withIntermediateDirectories: true)
        try? c.json.write(to: cacheFile, options: .atomic)
        if isNewer { apply(c, "online") } else { source = "online" }
        return isNewer
    }
}
