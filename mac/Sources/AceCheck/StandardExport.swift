import AppKit
import SwiftUI
import UniformTypeIdentifiers

// 「下载标准」：与 Windows 版 StandardExport.cs 对应。Excel（手写 OpenXML + 存储式 ZIP，内嵌 Logo）/ PDF（SwiftUI 矢量排版，A4 分页，文字可选）/
// CSV（UTF-8 BOM，防 9:16 变时间、防公式）/ HTML（单文件，Logo base64）/ PNG（长图）。CMS 标准页眉用矢量重绘的 CMS Logo。

enum ExportFormat: String, CaseIterable, Identifiable {
    case xlsx, pdf, csv, html, png
    var id: String { rawValue }
    var ext: String { rawValue }

    var label: String {
        switch self {
        case .xlsx: return L.t("Excel 表格 (.xlsx)", "Excel workbook (.xlsx)")
        case .pdf: return L.t("PDF 文档 (.pdf)", "PDF document (.pdf)")
        case .csv: return L.t("CSV 表格 (.csv)", "CSV (.csv)")
        case .html: return L.t("网页 (.html)", "Web page (.html)")
        case .png: return L.t("图片 (.png)", "Image (.png)")
        }
    }

    var icon: String {
        switch self {
        case .xlsx: return "tablecells"
        case .pdf: return "doc.richtext"
        case .csv: return "list.bullet.rectangle"
        case .html: return "globe"
        case .png: return "photo"
        }
    }

    var utType: UTType {
        switch self {
        case .xlsx: return UTType(filenameExtension: "xlsx") ?? .data
        case .pdf: return .pdf
        case .csv: return .commaSeparatedText
        case .html: return .html
        case .png: return .png
        }
    }
}

struct ExRow {
    var no: Int
    var kindKey, kind, field, op, value, unit, level, when, requirement, sentence: String
    var rec: Bool
}

struct ExSection {
    var kindKey: String
    var kind: String
    var rows: [ExRow] = []
}

struct ExDoc {
    var name = "", ver = "", desc = "", time = "", summary = ""
    var total = 0, req = 0, rec = 0
    var cms = false
    var sections: [ExSection] = []
    var rows: [ExRow] = []
    var notes: [String] = []
}

/// 排版块（PNG/PDF 共用）
enum ExBlock {
    case header
    case section(Int, Bool)   // 序号, 是否续页
    case tableHead
    case row(ExRow, Bool)     // 行, 是否偶数行
    case notes
}

enum ExColor {
    static let ink = Color(red: 17 / 255, green: 24 / 255, blue: 39 / 255)
    static let sub = Color(red: 107 / 255, green: 114 / 255, blue: 128 / 255)
    static let faint = Color(red: 156 / 255, green: 163 / 255, blue: 175 / 255)
    static let line = Color(red: 229 / 255, green: 231 / 255, blue: 235 / 255)
    static let lineLight = Color(red: 240 / 255, green: 241 / 255, blue: 244 / 255)
    static let chip = Color(red: 243 / 255, green: 244 / 255, blue: 246 / 255)
    static let chipFg = Color(red: 55 / 255, green: 65 / 255, blue: 81 / 255)
    static let thBg = Color(red: 249 / 255, green: 250 / 255, blue: 251 / 255)
    static let even = Color(red: 252 / 255, green: 252 / 255, blue: 253 / 255)
    static let notesBg = Color(red: 248 / 255, green: 250 / 255, blue: 252 / 255)
    static let recBg = Color(red: 219 / 255, green: 234 / 255, blue: 254 / 255)
    static let recFg = Color(red: 37 / 255, green: 99 / 255, blue: 235 / 255)
    static let cyan = Color(red: 6 / 255, green: 182 / 255, blue: 212 / 255)

    static func kind(_ k: String) -> Color {
        switch k {
        case "video": return Color(red: 79 / 255, green: 70 / 255, blue: 229 / 255)
        case "image": return Color(red: 8 / 255, green: 145 / 255, blue: 178 / 255)
        case "audio": return Color(red: 217 / 255, green: 119 / 255, blue: 6 / 255)
        default: return Color(red: 5 / 255, green: 150 / 255, blue: 105 / 255)
        }
    }

    static func kindHex(_ k: String) -> String {
        switch k {
        case "video": return "#4F46E5"
        case "image": return "#0891B2"
        case "audio": return "#D97706"
        default: return "#059669"
        }
    }
}

@MainActor
enum StandardExport {
    static let pageW: CGFloat = 794, pageH: CGFloat = 1123, margin: CGFloat = 44
    static var contentW: CGFloat { pageW - margin * 2 }

    /// 默认文件名（不含扩展名）：标准名_版本，如「CMS物料允收标准_V2.1」
    static func fileBase(_ s: Standard) -> String {
        let v = s.version.trimmingCharacters(in: .whitespaces)
        var fn = s.displayName + (v.isEmpty ? "" : "_" + v)
        for c in ["/", ":", "\\", "?", "*", "\"", "<", ">", "|"] { fn = fn.replacingOccurrences(of: c, with: "_") }
        return fn
    }

    static func save(_ s: Standard, _ f: ExportFormat, to url: URL) throws {
        let d = build(s)
        let data: Data
        switch f {
        case .xlsx: data = xlsx(d)
        case .pdf: data = try pdf(d)
        case .csv: data = Data([0xEF, 0xBB, 0xBF]) + Data(csv(d).utf8)
        case .html: data = Data(html(d).utf8)
        case .png: data = try png(d)
        }
        try data.write(to: url, options: .atomic)
    }

    // ======================= 数据 =======================
    static func items(_ v: String) -> [String] {
        v.components(separatedBy: CharacterSet(charactersIn: ",，、;；|"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    static func showVal(_ f: FieldDef, _ v: String) -> String {
        let v = v.trimmingCharacters(in: .whitespaces)
        if f.key == "format" { return v.uppercased() }
        if f.kind == .text { return Fields.textValue(f.key, v) }
        return v
    }

    static func requirement(_ r: Rule, _ f: FieldDef) -> String {
        let u = (f.kind == .number && !f.unit.isEmpty) ? " " + f.unit : ""
        let v = r.value.trimmingCharacters(in: .whitespaces)
        switch r.op {
        case Ops.eq: return showVal(f, v) + u
        case Ops.ne: return "≠ " + showVal(f, v) + u
        case Ops.ge: return "≥ " + v + u
        case Ops.le: return "≤ " + v + u
        case Ops.between:
            let p = v.components(separatedBy: CharacterSet(charactersIn: "~～"))
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return (p.count == 2 ? p[0] + " ~ " + p[1] : v) + u
        case Ops.inList: return items(v).map { showVal(f, $0) }.joined(separator: " / ") + u
        case Ops.contains: return L.t("包含 ", "contains ") + v
        default: return v
        }
    }

    static func build(_ s: Standard) -> ExDoc {
        var d = ExDoc()
        d.name = s.titleWithVersion
        d.ver = s.version.trimmingCharacters(in: .whitespaces)
        d.desc = s.displayDescription
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm"
        d.time = df.string(from: Date())
        d.cms = isCms(s)
        let rules = s.rules.filter { $0.enabled && Fields.get($0.field) != nil }
        var order = ["video", "image", "audio", "subtitle"]
        for r in rules where !order.contains(r.kind) { order.append(r.kind) }
        var no = 0
        for k in order {
            let list = rules.filter { $0.kind == k }
            if list.isEmpty { continue }
            var sec = ExSection(kindKey: k, kind: MediaKind.from(key: k).name)
            for r in list {
                guard let f = Fields.get(r.field) else { continue }
                no += 1
                let when = Checker.condDisplay(r.when)
                let req = requirement(r, f)
                var extra: [String] = []
                if r.recommended { extra.append(L.t("建议", "recommended")) }
                if !when.isEmpty { extra.append(L.t("当 " + when + " 时", "when " + when)) }
                let sentence = f.name + ((r.op == Ops.eq || r.op == Ops.inList) ? L.t("：", ": ") : " ") + req +
                    (extra.isEmpty ? "" : L.t("（" + extra.joined(separator: "，") + "）", " (" + extra.joined(separator: ", ") + ")"))
                let row = ExRow(no: no, kindKey: k, kind: sec.kind, field: f.name, op: Ops.name(r.op),
                                value: r.value.trimmingCharacters(in: .whitespaces), unit: f.kind == .number ? f.unit : "",
                                level: Ops.levelName(r.level), when: when, requirement: req, sentence: sentence, rec: r.recommended)
                sec.rows.append(row)
                d.rows.append(row)
            }
            d.sections.append(sec)
        }
        d.total = d.rows.count
        d.rec = d.rows.filter { $0.rec }.count
        d.req = d.total - d.rec
        d.summary = (d.ver.isEmpty ? "" : L.t("版本 ", "Version ") + d.ver + "  ·  ") +
            L.t("共 \(d.total) 条规则（必须 \(d.req) · 建议 \(d.rec)）", "\(d.total) rules (\(d.req) required · \(d.rec) recommended)")
        d.notes = [
            L.t("级别：「必须」未达标判为不合格；「建议」未达标仅作提示，仍判为合格。",
                "Level: a failed \"Required\" rule fails the file; a failed \"Recommended\" rule is only a tip."),
            L.t("单位：文件大小 MB，时长 秒，码率 kbps（1 Mbps = 1000 kbps），音频采样率 Hz，宽 / 高 / 短边 像素（px）。",
                "Units: file size MB, duration seconds, bitrate kbps (1 Mbps = 1000 kbps), sample rate Hz, width / height / short side px."),
            L.t("容差：宽高比允许 1% 误差，帧率允许 ±0.05；编码名不区分大小写（H.264 = AVC，H.265 = HEVC）。",
                "Tolerance: aspect ratio 1%, frame rate ±0.05. Codec names are case-insensitive (H.264 = AVC, H.265 = HEVC)."),
            L.t("适用条件：素材满足该条件时才检查此规则，例如「短边 ≥ 1080」即 1080P 及以上。",
                "When: the rule is checked only if the file matches the condition, e.g. \"Short side ≥ 1080\" means 1080P and above."),
        ]
        return d
    }

    static var footer: String {
        L.t("由 AceCheck v\(AppInfo.version) 生成 · ", "Generated by AceCheck v\(AppInfo.version) · ") + AppInfo.homepage
    }

    static func head() -> [String] {
        ["#", L.t("媒体类型", "Media"), L.t("参数", "Field"), L.t("条件", "Operator"), L.t("标准值", "Value"), L.t("单位", "Unit"),
         L.t("级别", "Level"), L.t("适用条件", "When"), L.t("要求说明", "Requirement")]
    }

    static func cells(_ r: ExRow) -> [String] {
        [String(r.no), r.kind, r.field, r.op, r.value, r.unit, r.level, r.when, r.sentence]
    }

    // ======================= 图片工具 =======================
    static var appIcon: NSImage { NSApplication.shared.applicationIconImage ?? NSImage() }

    static func pngData(of image: NSImage, px: Int) -> Data {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return Data() }
        rep.size = NSSize(width: px, height: px)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:]) ?? Data()
    }

    /// 把 SwiftUI 视图渲染为 PNG，返回数据和像素尺寸
    static func renderPNG<V: View>(_ v: V, scale: CGFloat) -> (Data, CGSize)? {
        let r = ImageRenderer(content: v.environment(\.colorScheme, .light))
        r.scale = scale
        guard let cg = r.cgImage else { return nil }
        let rep = NSBitmapImageRep(cgImage: cg)
        guard let data = rep.representation(using: .png, properties: [:]) else { return nil }
        return (data, CGSize(width: cg.width, height: cg.height))
    }

    static func logoPNG(_ px: Int) -> Data { pngData(of: appIcon, px: px) }

    /// CMS 标准（预设或名称含 CMS）：导出页眉与标准管理详情顶部显示 CMS Logo
    static func isCms(_ s: Standard) -> Bool {
        s.presetId == "cms" || s.name.range(of: "CMS", options: .caseInsensitive) != nil
    }

    static func cmsLogoPNG(_ height: CGFloat) -> (Data, CGSize) {
        renderPNG(CmsLogoView(height: height).padding(2), scale: 1) ?? (Data(), CGSize(width: 1, height: 1))
    }

    // ======================= CSV =======================
    static func csvCell(_ s0: String) -> String {
        var s = s0
        if s.range(of: #"^\d+(\.\d+)?:\d+(\.\d+)?$"#, options: .regularExpression) != nil { s = "=\"" + s + "\"" }   // 防止 Excel 把 9:16 当成时间
        else if let c = s.first, "=+-@".contains(c) { s = "'" + s }                                                  // 防止被当成公式
        if s.contains(",") || s.contains("\"") || s.contains("\n") || s.contains("\r") {
            return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return s
    }

    static func csv(_ d: ExDoc) -> String {
        var out = head().map(csvCell).joined(separator: ",") + "\r\n"
        for r in d.rows { out += cells(r).map(csvCell).joined(separator: ",") + "\r\n" }
        return out
    }

    // ======================= HTML =======================
    static func h(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    static let css = """
    *{box-sizing:border-box}
    body{margin:0;background:#f4f5fa;color:#111827;font:14px/1.6 -apple-system,'PingFang SC','Segoe UI','Microsoft YaHei UI',system-ui,sans-serif}
    .page{max-width:1080px;margin:32px auto;background:#fff;border-radius:16px;box-shadow:0 10px 30px rgba(30,27,75,.08);overflow:hidden}
    .band{height:6px;background:linear-gradient(90deg,#4f46e5,#06b6d4)}
    .wrap{padding:28px 36px 24px}
    header{display:flex;gap:18px;align-items:center}
    header img{width:60px;height:60px;flex:none}
    .cmslogo{margin:0 0 16px}.cmslogo img{height:38px;display:block}
    footer .by{display:flex;align-items:center;gap:6px}footer .by img{width:16px;height:16px}
    .brand{font-size:12px;font-weight:700;letter-spacing:.12em;color:#4f46e5;text-transform:uppercase}
    h1{margin:2px 0 2px;font-size:24px;line-height:1.3}
    .desc{margin:0;color:#6b7280}
    .chips{display:flex;flex-wrap:wrap;gap:8px;margin:18px 0 6px}
    .chip{background:#f3f4f6;color:#374151;border-radius:999px;padding:3px 12px;font-size:12.5px}
    .chip b{color:#111827}
    .chip.ver,.chip.ver b{background:#4f46e5;color:#fff}
    section{margin-top:26px}
    h2{display:flex;align-items:center;gap:10px;margin:0 0 10px;font-size:15px}
    .kind{color:#fff;border-radius:8px;padding:2px 12px;font-size:13.5px}
    h2 small{color:#6b7280;font-weight:400;font-size:12.5px}
    table{width:100%;border-collapse:separate;border-spacing:0;border:1px solid #e5e7eb;border-radius:10px;overflow:hidden}
    th{background:#f9fafb;color:#4b5563;font-weight:600;font-size:12.5px;text-align:left;padding:9px 12px;border-bottom:1px solid #e5e7eb}
    td{padding:9px 12px;border-bottom:1px solid #f0f1f4;vertical-align:top}
    tr:last-child td{border-bottom:none}
    tbody tr:nth-child(even) td{background:#fcfcfd}
    td.no{color:#9ca3af;width:44px}
    td.field{width:150px}
    td.req{font-weight:600}
    td.when{color:#4f46e5;width:200px}
    td.lv{width:90px}
    .pill{display:inline-block;border-radius:999px;padding:1px 10px;font-size:12px;background:#f3f4f6;color:#374151}
    .pill.rec{background:#dbeafe;color:#2563eb;font-weight:600}
    .notes{margin-top:28px;background:#f8fafc;border:1px solid #e5e7eb;border-radius:10px;padding:14px 18px;color:#4b5563;font-size:13px}
    .notes h3{margin:0 0 6px;font-size:13.5px;color:#111827}
    .notes ul{margin:0;padding-left:18px}
    footer{margin-top:22px;padding-top:14px;border-top:1px solid #f0f1f4;color:#9ca3af;font-size:12px;display:flex;justify-content:space-between;gap:12px;flex-wrap:wrap}
    footer a{color:#9ca3af}
    @media print{body{background:#fff}.page{box-shadow:none;margin:0;max-width:none;border-radius:0}section{break-inside:auto}tr{break-inside:avoid}}
    """

    static func html(_ d: ExDoc) -> String {
        var s = "<!DOCTYPE html>\n<html lang=\"" + (L.zh ? "zh-CN" : "en") + "\">\n<head>\n<meta charset=\"utf-8\">\n"
        s += "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n"
        s += "<title>" + h(d.name) + " · AceCheck</title>\n"
        s += "<link rel=\"icon\" href=\"data:image/png;base64," + logoPNG(64).base64EncodedString() + "\">\n<style>\n" + css + "\n</style>\n</head>\n<body>\n"
        s += "<div class=\"page\"><div class=\"band\"></div><div class=\"wrap\">\n"
        if d.cms {
            s += "<div class=\"cmslogo\"><img alt=\"CMS\" src=\"data:image/png;base64," + cmsLogoPNG(120).0.base64EncodedString() + "\"></div>\n<header>"
        } else {
            s += "<header><img alt=\"AceCheck\" src=\"data:image/png;base64," + logoPNG(120).base64EncodedString() + "\">"
        }
        s += "<div><div class=\"brand\">" + h("AceCheck · " + L.t("物料标准", "Material Standard")) + "</div><h1>" + h(d.name) + "</h1>"
        if !d.desc.isEmpty { s += "<p class=\"desc\">" + h(d.desc) + "</p>" }
        s += "</div></header>\n<div class=\"chips\">"
        if !d.ver.isEmpty { s += "<span class=\"chip ver\">" + h(L.t("版本", "Version")) + " <b>" + h(d.ver) + "</b></span>" }
        s += "<span class=\"chip\">" + h(L.t("规则", "Rules")) + " <b>\(d.total)</b></span>"
        s += "<span class=\"chip\">" + h(L.t("必须", "Required")) + " <b>\(d.req)</b></span>"
        s += "<span class=\"chip\">" + h(L.t("建议", "Recommended")) + " <b>\(d.rec)</b></span>"
        s += "<span class=\"chip\">" + h(L.t("导出时间 ", "Exported ") + d.time) + "</span></div>\n"
        for sec in d.sections {
            s += "<section><h2><span class=\"kind\" style=\"background:" + ExColor.kindHex(sec.kindKey) + "\">" + h(sec.kind) + "</span><small>" +
                h(L.t("\(sec.rows.count) 条规则", "\(sec.rows.count) rules")) + "</small></h2>\n<table><thead><tr>"
            for t in ["#", L.t("参数", "Field"), L.t("要求", "Requirement"), L.t("级别", "Level"), L.t("适用条件", "When")] { s += "<th>" + h(t) + "</th>" }
            s += "</tr></thead><tbody>\n"
            for r in sec.rows {
                s += "<tr><td class=\"no\">\(r.no)</td><td class=\"field\">" + h(r.field) + "</td><td class=\"req\">" + h(r.requirement) +
                    "</td><td class=\"lv\"><span class=\"pill" + (r.rec ? " rec" : "") + "\">" + h(r.level) + "</span></td><td class=\"when\">" +
                    (r.when.isEmpty ? "<span style=\"color:#d1d5db\">—</span>" : h(r.when)) + "</td></tr>\n"
            }
            s += "</tbody></table></section>\n"
        }
        s += "<div class=\"notes\"><h3>" + h(L.t("说明", "Notes")) + "</h3><ul>"
        for n in d.notes { s += "<li>" + h(n) + "</li>" }
        s += "</ul></div>\n<footer><span class=\"by\"><img alt=\"\" src=\"data:image/png;base64," + logoPNG(32).base64EncodedString() + "\">" +
            h(L.t("由 AceCheck v\(AppInfo.version) 生成", "Generated by AceCheck v\(AppInfo.version)")) +
            "</span><a href=\"" + h(AppInfo.homepage) + "\">" + h(AppInfo.homepage) + "</a></footer>\n</div></div>\n</body>\n</html>\n"
        return s
    }

    // ======================= Excel (.xlsx) =======================
    static func x(_ s: String) -> String {
        var out = ""
        for ch in s.unicodeScalars {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default:
                if ch.value < 0x20 && ch != "\t" && ch != "\n" && ch != "\r" { continue }
                out.unicodeScalars.append(ch)
            }
        }
        return out
    }

    static func col(_ i: Int) -> String { String(Character(UnicodeScalar(UInt8(65 + i)))) }

    static func xlsx(_ d: ExDoc) -> Data {
        let nsMain = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
        let nsRel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        let sheetName = L.t("物料标准", "Standard")
        let hd = head()
        let nCol = hd.count
        let lastCol = col(nCol - 1)
        let o = d.cms ? 1 : 0            // CMS：第 1 行单独放 Logo，标题从 A 列开始
        let tc = d.cms ? 0 : 1
        let tcn = col(tc)
        let headRow = 5 + o
        let lastRow = headRow + d.rows.count

        var sd = ""
        var merges: [String] = []
        func cell(_ row: Int, _ c: Int, _ text: String, _ style: Int) -> String {
            "<c r=\"\(col(c))\(row)\" s=\"\(style)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">" + x(text) + "</t></is></c>"
        }
        if d.cms { sd += "<row r=\"1\" ht=\"36\" customHeight=\"1\"/>" }
        sd += "<row r=\"\(1 + o)\" ht=\"30\" customHeight=\"1\">" + cell(1 + o, tc, d.name, 1) + "</row>"
        sd += "<row r=\"\(2 + o)\" ht=\"18\" customHeight=\"1\">" + cell(2 + o, tc, d.desc, 2) + "</row>"
        sd += "<row r=\"\(3 + o)\" ht=\"18\" customHeight=\"1\">" +
            cell(3 + o, tc, d.summary + "  ·  " + L.t("导出时间 ", "Exported ") + d.time + "  ·  AceCheck v" + AppInfo.version, 2) + "</row>"
        sd += "<row r=\"\(4 + o)\" ht=\"8\" customHeight=\"1\"/>"
        for i in 1...3 { merges.append("\(tcn)\(i + o):\(lastCol)\(i + o)") }
        sd += "<row r=\"\(headRow)\" ht=\"24\" customHeight=\"1\">"
        for c in 0..<nCol { sd += cell(headRow, c, hd[c], 3) }
        sd += "</row>"
        var rn = headRow
        for r in d.rows {
            rn += 1
            let v = cells(r)
            sd += "<row r=\"\(rn)\" ht=\"20\" customHeight=\"1\">"
            for c in 0..<nCol {
                let st: Int
                switch c {
                case 0: st = 11
                case 1: st = 13
                case 3, 5: st = 5
                case 4: st = 6
                case 6: st = r.rec ? 7 : 12
                case 7: st = 8
                default: st = 4
                }
                sd += cell(rn, c, v[c], st)
            }
            sd += "</row>"
        }
        rn += 2
        sd += "<row r=\"\(rn)\" ht=\"20\" customHeight=\"1\">" + cell(rn, 0, L.t("说明", "Notes"), 9) + "</row>"
        for n in d.notes {
            rn += 1
            sd += "<row r=\"\(rn)\" ht=\"18\" customHeight=\"1\">" + cell(rn, 0, "• " + n, 10) + "</row>"
            merges.append("A\(rn):\(lastCol)\(rn)")
        }
        rn += 2
        sd += "<row r=\"\(rn)\">" + cell(rn, 0, footer, 10) + "</row>"
        merges.append("A\(rn):\(lastCol)\(rn)")

        let widths: [Double] = [7, 10, 14, 11, 24, 7, 10, 20, 52]
        var ws = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
        ws += "<worksheet xmlns=\"\(nsMain)\" xmlns:r=\"\(nsRel)\">"
        ws += "<sheetPr><pageSetUpPr fitToPage=\"1\"/></sheetPr>"
        ws += "<dimension ref=\"A1:\(lastCol)\(rn)\"/>"
        ws += "<sheetViews><sheetView workbookViewId=\"0\" showGridLines=\"0\" zoomScale=\"110\" zoomScaleNormal=\"110\"><pane ySplit=\"\(headRow)\" topLeftCell=\"A\(headRow + 1)\" activePane=\"bottomLeft\" state=\"frozen\"/><selection pane=\"bottomLeft\" activeCell=\"A\(headRow + 1)\" sqref=\"A\(headRow + 1)\"/></sheetView></sheetViews>"
        ws += "<sheetFormatPr defaultRowHeight=\"18\"/><cols>"
        for (i, w) in widths.enumerated() { ws += "<col min=\"\(i + 1)\" max=\"\(i + 1)\" width=\"\(w)\" customWidth=\"1\"/>" }
        ws += "</cols><sheetData>" + sd + "</sheetData>"
        ws += "<autoFilter ref=\"A\(headRow):\(lastCol)\(lastRow)\"/>"
        ws += "<mergeCells count=\"\(merges.count)\">" + merges.map { "<mergeCell ref=\"\($0)\"/>" }.joined() + "</mergeCells>"
        ws += "<pageMargins left=\"0.5\" right=\"0.5\" top=\"0.6\" bottom=\"0.6\" header=\"0.3\" footer=\"0.3\"/>"
        ws += "<pageSetup paperSize=\"9\" orientation=\"landscape\" fitToWidth=\"1\" fitToHeight=\"0\"/>"
        ws += "<headerFooter><oddFooter>&amp;L" + x("AceCheck · " + d.name) + "&amp;R&amp;P / &amp;N</oddFooter></headerFooter>"
        ws += "<drawing r:id=\"rId1\"/></worksheet>"

        let font = "Microsoft YaHei"
        func fnt(_ sz: String, _ color: String, _ bold: Bool) -> String {
            "<font>" + (bold ? "<b/>" : "") + "<sz val=\"\(sz)\"/><color rgb=\"FF\(color)\"/><name val=\"\(font)\"/><family val=\"2\"/></font>"
        }
        var styles = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n<styleSheet xmlns=\"\(nsMain)\">"
        styles += "<fonts count=\"9\">" + fnt("10", "111827", false) + fnt("10", "111827", true) + fnt("16", "1E1B4B", true) +
            fnt("10", "FFFFFF", true) + fnt("9.5", "6B7280", false) + fnt("10", "2563EB", true) + fnt("10", "4F46E5", false) +
            fnt("11", "111827", true) + fnt("10", "4F46E5", true) + "</fonts>"
        styles += "<fills count=\"5\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill>" +
            "<fill><patternFill patternType=\"solid\"><fgColor rgb=\"FF4F46E5\"/><bgColor indexed=\"64\"/></patternFill></fill>" +
            "<fill><patternFill patternType=\"solid\"><fgColor rgb=\"FFF3F4F6\"/><bgColor indexed=\"64\"/></patternFill></fill>" +
            "<fill><patternFill patternType=\"solid\"><fgColor rgb=\"FFDBEAFE\"/><bgColor indexed=\"64\"/></patternFill></fill></fills>"
        styles += "<borders count=\"2\"><border><left/><right/><top/><bottom/><diagonal/></border>" +
            "<border><left style=\"thin\"><color rgb=\"FFE5E7EB\"/></left><right style=\"thin\"><color rgb=\"FFE5E7EB\"/></right><top style=\"thin\"><color rgb=\"FFE5E7EB\"/></top><bottom style=\"thin\"><color rgb=\"FFE5E7EB\"/></bottom><diagonal/></border></borders>"
        styles += "<cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs>"
        func xf(_ fontId: Int, _ fillId: Int, _ borderId: Int, _ align: String) -> String {
            "<xf numFmtId=\"49\" fontId=\"\(fontId)\" fillId=\"\(fillId)\" borderId=\"\(borderId)\" xfId=\"0\" applyNumberFormat=\"1\" applyFont=\"1\" applyFill=\"1\" applyBorder=\"1\" applyAlignment=\"1\"><alignment \(align)/></xf>"
        }
        let la = "horizontal=\"left\" vertical=\"center\" wrapText=\"1\""
        let ca = "horizontal=\"center\" vertical=\"center\" wrapText=\"1\""
        let vc = "vertical=\"center\""
        let xfs = [
            xf(0, 0, 0, vc), xf(2, 0, 0, vc), xf(4, 0, 0, vc), xf(3, 2, 1, ca), xf(0, 0, 1, la), xf(0, 0, 1, ca), xf(1, 0, 1, la),
            xf(5, 4, 1, ca), xf(6, 0, 1, la), xf(7, 0, 0, vc), xf(4, 0, 0, vc), xf(4, 0, 1, ca), xf(0, 3, 1, ca), xf(8, 0, 1, ca),
        ]
        styles += "<cellXfs count=\"\(xfs.count)\">" + xfs.joined() + "</cellXfs>"
        styles += "<cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles></styleSheet>"

        let q = "'" + sheetName.replacingOccurrences(of: "'", with: "''") + "'"
        let workbook = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n<workbook xmlns=\"\(nsMain)\" xmlns:r=\"\(nsRel)\">" +
            "<bookViews><workbookView/></bookViews><sheets><sheet name=\"" + x(sheetName) + "\" sheetId=\"1\" r:id=\"rId1\"/></sheets>" +
            "<definedNames><definedName name=\"_xlnm._FilterDatabase\" localSheetId=\"0\" hidden=\"1\">" + x(q) + "!$A$\(headRow):$\(lastCol)$\(lastRow)</definedName>" +
            "<definedName name=\"_xlnm.Print_Titles\" localSheetId=\"0\">" + x(q) + "!$\(headRow):$\(headRow)</definedName></definedNames></workbook>"

        let emu = 9525
        let pair: (Data, CGSize) = d.cms ? cmsLogoPNG(144) : (logoPNG(184), CGSize(width: 184, height: 184))
        let logo = pair.0, lsz = pair.1
        let logoH = (d.cms ? 36 : 46) * emu
        let logoW = Int(Double(logoH) * Double(lsz.width) / Double(max(1, lsz.height)))
        let drawing = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n" +
            "<xdr:wsDr xmlns:xdr=\"http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing\" xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:r=\"\(nsRel)\">" +
            "<xdr:oneCellAnchor><xdr:from><xdr:col>0</xdr:col><xdr:colOff>\(4 * emu)</xdr:colOff><xdr:row>0</xdr:row><xdr:rowOff>\(6 * emu)</xdr:rowOff></xdr:from>" +
            "<xdr:ext cx=\"\(logoW)\" cy=\"\(logoH)\"/><xdr:pic><xdr:nvPicPr><xdr:cNvPr id=\"2\" name=\"Logo\" descr=\"" + (d.cms ? "CMS" : "AceCheck") + "\"/><xdr:cNvPicPr><a:picLocks noChangeAspect=\"1\"/></xdr:cNvPicPr></xdr:nvPicPr>" +
            "<xdr:blipFill><a:blip r:embed=\"rId1\"/><a:stretch><a:fillRect/></a:stretch></xdr:blipFill>" +
            "<xdr:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"\(logoW)\" cy=\"\(logoH)\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></xdr:spPr></xdr:pic><xdr:clientData/></xdr:oneCellAnchor></xdr:wsDr>"

        let relNs = "http://schemas.openxmlformats.org/package/2006/relationships"
        let typ = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/"
        let decl = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
        let ct = decl + "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">" +
            "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/>" +
            "<Default Extension=\"png\" ContentType=\"image/png\"/>" +
            "<Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/>" +
            "<Override PartName=\"/xl/worksheets/sheet1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>" +
            "<Override PartName=\"/xl/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/>" +
            "<Override PartName=\"/xl/drawings/drawing1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.drawing+xml\"/>" +
            "<Override PartName=\"/docProps/core.xml\" ContentType=\"application/vnd.openxmlformats-package.core-properties+xml\"/></Types>"
        let rootRels = decl + "<Relationships xmlns=\"\(relNs)\"><Relationship Id=\"rId1\" Type=\"\(typ)officeDocument\" Target=\"xl/workbook.xml\"/>" +
            "<Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties\" Target=\"docProps/core.xml\"/></Relationships>"
        let wbRels = decl + "<Relationships xmlns=\"\(relNs)\"><Relationship Id=\"rId1\" Type=\"\(typ)worksheet\" Target=\"worksheets/sheet1.xml\"/>" +
            "<Relationship Id=\"rId2\" Type=\"\(typ)styles\" Target=\"styles.xml\"/></Relationships>"
        let sheetRels = decl + "<Relationships xmlns=\"\(relNs)\"><Relationship Id=\"rId1\" Type=\"\(typ)drawing\" Target=\"../drawings/drawing1.xml\"/></Relationships>"
        let drawRels = decl + "<Relationships xmlns=\"\(relNs)\"><Relationship Id=\"rId1\" Type=\"\(typ)image\" Target=\"../media/image1.png\"/></Relationships>"
        let iso = ISO8601DateFormatter()
        let now = iso.string(from: Date())
        let core = decl + "<cp:coreProperties xmlns:cp=\"http://schemas.openxmlformats.org/package/2006/metadata/core-properties\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:dcterms=\"http://purl.org/dc/terms/\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">" +
            "<dc:title>" + x(d.name) + "</dc:title><dc:creator>AceCheck</dc:creator>" +
            "<dcterms:created xsi:type=\"dcterms:W3CDTF\">\(now)</dcterms:created><dcterms:modified xsi:type=\"dcterms:W3CDTF\">\(now)</dcterms:modified></cp:coreProperties>"

        var zip = ZipWriter()
        zip.add("[Content_Types].xml", Data(ct.utf8))
        zip.add("_rels/.rels", Data(rootRels.utf8))
        zip.add("docProps/core.xml", Data(core.utf8))
        zip.add("xl/workbook.xml", Data(workbook.utf8))
        zip.add("xl/_rels/workbook.xml.rels", Data(wbRels.utf8))
        zip.add("xl/styles.xml", Data(styles.utf8))
        zip.add("xl/worksheets/sheet1.xml", Data(ws.utf8))
        zip.add("xl/worksheets/_rels/sheet1.xml.rels", Data(sheetRels.utf8))
        zip.add("xl/drawings/drawing1.xml", Data(drawing.utf8))
        zip.add("xl/drawings/_rels/drawing1.xml.rels", Data(drawRels.utf8))
        zip.add("xl/media/image1.png", logo)
        return zip.finish()
    }

    // ======================= PNG / PDF（SwiftUI 排版） =======================
    static func blockView(_ d: ExDoc, _ b: ExBlock) -> some View {
        ExBlockView(d: d, block: b).frame(width: contentW, alignment: .leading)
    }

    static func height(_ d: ExDoc, _ b: ExBlock) -> CGFloat {
        let r = ImageRenderer(content: blockView(d, b).environment(\.colorScheme, .light))
        r.proposedSize = ProposedViewSize(width: contentW, height: nil)
        var h: CGFloat = 0
        r.render { size, _ in h = size.height }
        return h
    }

    static func allBlocks(_ d: ExDoc) -> [ExBlock] {
        var list: [ExBlock] = [.header]
        for (i, sec) in d.sections.enumerated() {
            list.append(.section(i, false))
            list.append(.tableHead)
            for (j, r) in sec.rows.enumerated() { list.append(.row(r, j % 2 == 1)) }
        }
        list.append(.notes)
        return list
    }

    /// A4 分页：区块标题与表头、首行不拆开；表格跨页时在新页补「（续）」标题和表头
    static func paginate(_ d: ExDoc) -> [[ExBlock]] {
        let avail: CGFloat = pageH - 6 - 34 - 64
        var pages: [[ExBlock]] = [[]]
        var y: CGFloat = 0
        func newPage() { pages.append([]); y = 0 }
        func place(_ b: ExBlock, _ h: CGFloat) {
            if y + h > avail && !(pages.last ?? []).isEmpty { newPage() }
            pages[pages.count - 1].append(b)
            y += h
        }
        place(.header, height(d, .header))
        let headH = height(d, .tableHead)
        for (i, sec) in d.sections.enumerated() {
            let secH = height(d, .section(i, false))
            let contH = height(d, .section(i, true))
            let rowHs = sec.rows.enumerated().map { height(d, .row($0.element, $0.offset % 2 == 1)) }
            if y + secH + headH + (rowHs.first ?? 0) > avail && y > 0 { newPage() }
            place(.section(i, false), secH)
            place(.tableHead, headH)
            for (j, r) in sec.rows.enumerated() {
                if y + rowHs[j] > avail {
                    newPage()
                    place(.section(i, true), contH)
                    place(.tableHead, headH)
                }
                place(.row(r, j % 2 == 1), rowHs[j])
            }
        }
        place(.notes, height(d, .notes))
        return pages.filter { !$0.isEmpty }
    }

    static func pdf(_ d: ExDoc) throws -> Data {
        let pages = paginate(d)
        let out = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)
        guard let consumer = CGDataConsumer(data: out as CFMutableData) else { throw AceError("无法创建 PDF", "Can't create the PDF") }
        let info: [CFString: Any] = [kCGPDFContextTitle: d.name + " · AceCheck", kCGPDFContextCreator: "AceCheck " + AppInfo.version]
        guard let ctx = CGContext(consumer: consumer, mediaBox: &box, info as CFDictionary) else { throw AceError("无法创建 PDF", "Can't create the PDF") }
        let k = box.width / pageW
        for (i, blocks) in pages.enumerated() {
            let view = ExPageView(d: d, blocks: blocks, page: i + 1, pages: pages.count).environment(\.colorScheme, .light)
            let r = ImageRenderer(content: view)
            r.proposedSize = ProposedViewSize(width: pageW, height: pageH)
            r.render { _, draw in
                ctx.beginPDFPage(nil)
                ctx.saveGState()
                ctx.scaleBy(x: k, y: k)
                draw(ctx)
                ctx.restoreGState()
                ctx.endPDFPage()
            }
        }
        ctx.closePDF()
        return out as Data
    }

    static func png(_ d: ExDoc) throws -> Data {
        let view = ExLongView(d: d, blocks: allBlocks(d))
        guard let res = renderPNG(view, scale: 2.25) else { throw AceError("无法生成图片", "Can't render the image") }
        return res.0
    }
}

// ---------------- SwiftUI 排版视图 ----------------
struct ExChip: View {
    let text: String
    var fg: Color = ExColor.chipFg
    var bg: Color = ExColor.chip
    var body: some View {
        Text(text).font(.system(size: 11.5)).foregroundColor(fg)
            .padding(.horizontal, 11).frame(height: 24)
            .background(Capsule().fill(bg))
            .fixedSize()
    }
}

struct ExBlockView: View {
    let d: ExDoc
    let block: ExBlock

    static let wNo: CGFloat = 40, wField: CGFloat = 128, wLevel: CGFloat = 80, wWhen: CGFloat = 170

    var body: some View {
        switch block {
        case .header: header
        case let .section(i, cont): sectionTitle(d.sections[i], cont)
        case .tableHead: tableHead
        case let .row(r, even): row(r, even)
        case .notes: notes
        }
    }

    var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            if d.cms { CmsLogoView(height: 34).padding(.bottom, 14) }
            HStack(alignment: .center, spacing: 14) {
                if !d.cms { Image(nsImage: StandardExport.appIcon).resizable().frame(width: 60, height: 60) }
                VStack(alignment: .leading, spacing: 3) {
                    Text("ACECHECK · " + L.t("物料标准", "MATERIAL STANDARD"))
                        .font(.system(size: 11, weight: .bold)).foregroundColor(Palette.primary)
                    Text(d.name).font(.system(size: 24, weight: .bold)).foregroundColor(ExColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if !d.desc.isEmpty {
                        Text(d.desc).font(.system(size: 12.5)).foregroundColor(ExColor.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            HStack(spacing: 8) {
                if !d.ver.isEmpty { ExChip(text: L.t("版本 ", "Version ") + d.ver, fg: .white, bg: Palette.primary) }
                ExChip(text: L.t("规则 ", "Rules ") + "\(d.total)")
                ExChip(text: L.t("必须 ", "Required ") + "\(d.req)")
                ExChip(text: L.t("建议 ", "Recommended ") + "\(d.rec)")
                ExChip(text: L.t("导出时间 ", "Exported ") + d.time)
            }
            .padding(.top, 14)
            Rectangle().fill(ExColor.lineLight).frame(height: 1).padding(.top, 14)
        }
    }

    func sectionTitle(_ s: ExSection, _ cont: Bool) -> some View {
        HStack(spacing: 10) {
            Text(s.kind + (cont ? L.t("（续）", " (cont.)") : ""))
                .font(.system(size: 13.5, weight: .bold)).foregroundColor(.white)
                .padding(.horizontal, 12).frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 8).fill(ExColor.kind(s.kindKey)))
            Text(L.t("\(s.rows.count) 条规则", "\(s.rows.count) rules")).font(.system(size: 11.5)).foregroundColor(ExColor.sub)
            Spacer(minLength: 0)
        }
        .padding(.top, cont ? 0 : 20)
        .padding(.bottom, 10)
    }

    func cellsRow<A: View, B: View, C: View, D: View, E: View>(_ a: A, _ b: B, _ c: C, _ e: D, _ f: E) -> some View {
        HStack(alignment: .center, spacing: 0) {
            a.frame(width: Self.wNo, alignment: .leading)
            b.frame(width: Self.wField, alignment: .leading)
            c.frame(maxWidth: .infinity, alignment: .leading)
            e.frame(width: Self.wLevel, alignment: .leading)
            f.frame(width: Self.wWhen, alignment: .leading)
        }
        .padding(.horizontal, 12)
    }

    var tableHead: some View {
        cellsRow(Text("#"), Text(L.t("参数", "Field")), Text(L.t("要求", "Requirement")), Text(L.t("级别", "Level")), Text(L.t("适用条件", "When")))
            .font(.system(size: 11.5, weight: .semibold)).foregroundColor(Color(red: 75 / 255, green: 85 / 255, blue: 99 / 255))
            .frame(height: 32)
            .background(ExColor.thBg)
            .overlay(Rectangle().stroke(ExColor.line, lineWidth: 1))
    }

    func row(_ r: ExRow, _ even: Bool) -> some View {
        cellsRow(
            Text("\(r.no)").foregroundColor(ExColor.faint),
            Text(r.field).foregroundColor(ExColor.ink),
            Text(r.requirement).fontWeight(.semibold).foregroundColor(ExColor.ink).fixedSize(horizontal: false, vertical: true),
            Text(r.level).font(.system(size: 11, weight: r.rec ? .semibold : .regular))
                .foregroundColor(r.rec ? ExColor.recFg : ExColor.chipFg)
                .padding(.horizontal, 9).frame(height: 20)
                .background(Capsule().fill(r.rec ? ExColor.recBg : ExColor.chip)),
            Text(r.when.isEmpty ? "—" : r.when).foregroundColor(r.when.isEmpty ? ExColor.line : Palette.primary)
                .fixedSize(horizontal: false, vertical: true)
        )
        .font(.system(size: 12))
        .padding(.vertical, 8)
        .frame(minHeight: 34)
        .background(even ? ExColor.even : Color.white)
        .overlay(alignment: .bottom) { Rectangle().fill(ExColor.line).frame(height: 1) }
        .overlay(alignment: .leading) { Rectangle().fill(ExColor.line).frame(width: 1) }
        .overlay(alignment: .trailing) { Rectangle().fill(ExColor.line).frame(width: 1) }
    }

    var notes: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L.t("说明", "Notes")).font(.system(size: 12.5, weight: .bold)).foregroundColor(ExColor.ink)
            ForEach(Array(d.notes.enumerated()), id: \.offset) { _, n in
                HStack(alignment: .top, spacing: 6) {
                    Text("•").foregroundColor(Palette.primary)
                    Text(n).foregroundColor(Color(red: 75 / 255, green: 85 / 255, blue: 99 / 255))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 11.5))
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(ExColor.notesBg))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(ExColor.line, lineWidth: 1))
        .padding(.top, 24)
    }
}

struct ExFooter: View {
    let page: Int
    let pages: Int
    var body: some View {
        HStack(spacing: 6) {
            Image(nsImage: StandardExport.appIcon).resizable().frame(width: 14, height: 14)
            Text(StandardExport.footer)
            Spacer(minLength: 8)
            if pages > 0 { Text("\(page) / \(pages)") }
        }
        .font(.system(size: 10))
        .foregroundColor(ExColor.faint)
        .padding(.top, 10)
        .overlay(alignment: .top) { Rectangle().fill(ExColor.lineLight).frame(height: 1) }
    }
}

struct ExBand: View {
    var body: some View {
        LinearGradient(colors: [Palette.primary, ExColor.cyan], startPoint: .leading, endPoint: .trailing).frame(height: 6)
    }
}

/// PDF 单页（A4，逻辑宽 794 × 高 1123）
struct ExPageView: View {
    let d: ExDoc
    let blocks: [ExBlock]
    let page: Int
    let pages: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ExBand()
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<blocks.count, id: \.self) { i in ExBlockView(d: d, block: blocks[i]) }
            }
            .frame(width: StandardExport.contentW, alignment: .leading)
            .padding(.horizontal, StandardExport.margin)
            .padding(.top, 34)
            Spacer(minLength: 0)
            ExFooter(page: page, pages: pages)
                .padding(.horizontal, StandardExport.margin)
                .padding(.bottom, 24)
        }
        .frame(width: StandardExport.pageW, height: StandardExport.pageH, alignment: .topLeading)
        .background(Color.white)
    }
}

/// PNG 长图
struct ExLongView: View {
    let d: ExDoc
    let blocks: [ExBlock]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ExBand()
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<blocks.count, id: \.self) { i in ExBlockView(d: d, block: blocks[i]) }
            }
            .frame(width: StandardExport.contentW, alignment: .leading)
            .padding(.horizontal, StandardExport.margin)
            .padding(.top, 34)
            ExFooter(page: 0, pages: 0)
                .padding(.horizontal, StandardExport.margin)
                .padding(.top, 26)
                .padding(.bottom, 24)
        }
        .frame(width: StandardExport.pageW, alignment: .topLeading)
        .background(Color.white)
    }
}

/// CMS 新 Logo（按用户提供的样图矢量重绘：蓝色柱状条 + 斜杠 + 粗体 CMS + 底部横线），与 Windows 版 DrawCmsLogo 一致
struct CmsLogoView: View {
    let height: CGFloat
    static let designW: CGFloat = 88, designH: CGFloat = 21
    static let textX: CGFloat = 50.3
    /// 实际宽度：按 CMS 字样的真实字宽计算（系统 Black 字体比设计稿宽，固定 88 会把「S」切掉），与 Windows 版 max(CmsW, textRight) 一致
    static let fullW: CGFloat = {
        let w = ("CMS" as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 17, weight: .black)]).width
        return max(designW, textX + ceil(w) + 1.5)
    }()
    static let bars: [CGFloat] = [10, 13, 18, 11, 14, 8.5, 16, 12, 18, 10, 14, 11.5, 15.5]

    var body: some View {
        let k = height / Self.designH
        Canvas { ctx, _ in
            ctx.scaleBy(x: k, y: k)
            let baseY: CGFloat = 18.3
            let dark = Color(red: 59 / 255, green: 130 / 255, blue: 236 / 255)
            let light = Color(red: 150 / 255, green: 196 / 255, blue: 250 / 255)
            for (i, bh) in Self.bars.enumerated() {
                ctx.fill(Path(CGRect(x: 0.8 + CGFloat(i) * 3.05, y: baseY - bh, width: 2.1, height: bh)), with: .color(i % 2 == 0 ? dark : light))
            }
            var slash = Path()
            slash.move(to: CGPoint(x: 40.6, y: baseY))
            slash.addLine(to: CGPoint(x: 43.6, y: baseY))
            slash.addLine(to: CGPoint(x: 48.6, y: 1.2))
            slash.addLine(to: CGPoint(x: 45.6, y: 1.2))
            slash.closeSubpath()
            ctx.fill(slash, with: .color(Color(red: 96 / 255, green: 152 / 255, blue: 240 / 255)))
            let t = ctx.resolve(Text("CMS").font(.system(size: 17, weight: .black)).foregroundColor(Color(red: 27 / 255, green: 54 / 255, blue: 104 / 255)))
            ctx.draw(t, at: CGPoint(x: Self.textX, y: baseY + 0.2), anchor: .init(x: 0, y: 0.78))
            ctx.fill(Path(CGRect(x: 0, y: baseY + 0.4, width: Self.fullW, height: 2.1)), with: .color(Color(red: 47 / 255, green: 109 / 255, blue: 224 / 255)))
            ctx.fill(Path(CGRect(x: 0, y: baseY + 2.5, width: Self.fullW, height: 0.7)), with: .color(Color(red: 170 / 255, green: 205 / 255, blue: 250 / 255)))
        }
        .frame(width: Self.fullW * k, height: height)
    }
}

// ---------------- 最简 ZIP 写入（存储方式，不压缩；xlsx 用） ----------------
struct ZipWriter {
    private var body = Data()
    private var central = Data()
    private var count: UInt16 = 0

    private static let crcTable: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32(_ d: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in d { c = crcTable[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }

    private static func le16(_ v: UInt16, _ d: inout Data) { d.append(UInt8(v & 0xFF)); d.append(UInt8(v >> 8)) }
    private static func le32(_ v: UInt32, _ d: inout Data) { for i in 0..<4 { d.append(UInt8((v >> (8 * UInt32(i))) & 0xFF)) } }

    mutating func add(_ name: String, _ content: Data) {
        let nameData = Data(name.utf8)
        let crc = Self.crc32(content)
        let size = UInt32(content.count)
        let offset = UInt32(body.count)
        Self.le32(0x0403_4B50, &body)
        Self.le16(20, &body); Self.le16(0x0800, &body); Self.le16(0, &body)   // 版本、UTF-8 文件名、存储
        Self.le16(0, &body); Self.le16(0x21, &body)                            // 时间、日期（1980-01-01）
        Self.le32(crc, &body); Self.le32(size, &body); Self.le32(size, &body)
        Self.le16(UInt16(nameData.count), &body); Self.le16(0, &body)
        body.append(nameData)
        body.append(content)

        Self.le32(0x0201_4B50, &central)
        Self.le16(20, &central); Self.le16(20, &central); Self.le16(0x0800, &central); Self.le16(0, &central)
        Self.le16(0, &central); Self.le16(0x21, &central)
        Self.le32(crc, &central); Self.le32(size, &central); Self.le32(size, &central)
        Self.le16(UInt16(nameData.count), &central); Self.le16(0, &central); Self.le16(0, &central)
        Self.le16(0, &central); Self.le16(0, &central); Self.le32(0, &central); Self.le32(offset, &central)
        central.append(nameData)
        count += 1
    }

    func finish() -> Data {
        var out = body
        out.append(central)
        var end = Data()
        Self.le32(0x0605_4B50, &end)
        Self.le16(0, &end); Self.le16(0, &end); Self.le16(count, &end); Self.le16(count, &end)
        Self.le32(UInt32(central.count), &end); Self.le32(UInt32(body.count), &end); Self.le16(0, &end)
        out.append(end)
        return out
    }
}
