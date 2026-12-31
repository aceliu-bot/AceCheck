import CoreMedia
import Foundation
import ImageIO

/// 扩展信息（只展示，不参与标准比对）：分组 + 名称 + 值；note 非空表示需要留意（详情里橙色提示）。
struct ExtraItem: Identifiable {
    let id = UUID()
    let group: Tx
    let name: Tx
    let value: Tx
    let note: Tx?
    /// true = 只是说明，不用处理（灰色，不带警告图标）
    var noteInfo = false
}

/// 详细参数（与 Windows 版 MediaExtra.cs 对应）：图片 EXIF / ICC / 色彩模式，
/// 音视频的 Profile/Level、像素格式、色彩、HDR、扫描方式、moov 位置、轨道等。
/// 只用已有的 ImageIO / AVFoundation / ffprobe 结果，不额外解码画面。
enum MediaExtra {
    static let gShot = Tx("拍摄信息 (EXIF)", "Capture (EXIF)")
    static let gImg = Tx("图像", "Image")
    static let gCont = Tx("容器", "Container")
    static let gVid = Tx("视频流", "Video stream")
    static let gAud = Tx("音频流", "Audio stream")
    static let gFile = Tx("文件", "File")

    static func add(_ m: inout MediaItem, _ g: Tx, _ zh: String, _ en: String, _ v: Tx, note: Tx? = nil, info: Bool = false) {
        if v.zh.isEmpty { return }
        m.extra.append(ExtraItem(group: g, name: Tx(zh, en), value: v, note: note, noteInfo: info))
    }

    static func addS(_ m: inout MediaItem, _ g: Tx, _ zh: String, _ en: String, _ s: String?, note: Tx? = nil) {
        guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return }
        add(&m, g, zh, en, Tx.same(s), note: note)
    }

    static func n(_ v: Double) -> String {
        var s = String(format: "%.3f", v)
        while s.contains(".") && (s.hasSuffix("0") || s.hasSuffix(".")) { s.removeLast() }
        return s
    }

    static let yes = Tx("有", "Yes"), no = Tx("无", "No")

    // ======================= 文件 =======================
    static func fileInfo(_ m: inout MediaItem) {
        guard let a = try? FileManager.default.attributesOfItem(atPath: m.path) else { return }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        if let d = a[.modificationDate] as? Date { addS(&m, gFile, "修改时间", "Modified", f.string(from: d)) }
        if let d = a[.creationDate] as? Date { addS(&m, gFile, "创建时间", "Created", f.string(from: d)) }
    }

    // ======================= 图片 =======================
    static func image(_ m: inout MediaItem, src: CGImageSource, props: [CFString: Any]) {
        imageBasics(&m, src: src, props: props)
        exif(&m, props: props)
    }

    private static func dbl(_ d: [CFString: Any]?, _ k: CFString) -> Double? {
        guard let v = d?[k] else { return nil }
        if let x = v as? NSNumber { return x.doubleValue }
        if let s = v as? String { return Double(s) }
        if let arr = v as? [NSNumber], let f = arr.first { return f.doubleValue }
        return nil
    }

    private static func s(_ d: [CFString: Any]?, _ k: CFString) -> String? {
        guard let v = d?[k] as? String else { return nil }
        let t = v.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0")))
        return t.isEmpty ? nil : t
    }

    private static func imageBasics(_ m: inout MediaItem, src: CGImageSource, props: [CFString: Any]) {
        let w = Int(dbl(props, kCGImagePropertyPixelWidth) ?? 0), h = Int(dbl(props, kCGImagePropertyPixelHeight) ?? 0)
        if w > 0 && h > 0 {
            addS(&m, gImg, "存储尺寸", "Stored size", "\(w) × \(h)  (" + String(format: "%.2f", Double(w) * Double(h) / 1e6) + " MP)")
        }
        if let dx = dbl(props, kCGImagePropertyDPIWidth), dx > 0 {
            let dy = dbl(props, kCGImagePropertyDPIHeight) ?? dx
            addS(&m, gImg, "分辨率", "Resolution", n((dx * 10).rounded() / 10) + " × " + n((dy * 10).rounded() / 10) + " DPI")
        }

        let model = s(props, kCGImagePropertyColorModel) ?? "RGB"
        let alpha = (props[kCGImagePropertyHasAlpha] as? NSNumber)?.boolValue ?? false
        var indexed = false
        if let png = props[kCGImagePropertyPNGDictionary] as? [CFString: Any],
           let t = (png["ColorType" as CFString] as? NSNumber)?.intValue, t == 3 { indexed = true }

        var ch = 3
        if indexed {
            add(&m, gImg, "色彩模式", "Color mode", Tx("索引色（调色板）", "Indexed (palette)"))
            ch = 1
        } else if model == (kCGImagePropertyColorModelCMYK as String) {
            add(&m, gImg, "色彩模式", "Color mode", Tx.same("CMYK"),
                note: Tx("印刷色彩模式，屏幕/投放平台可能偏色或无法上传", "Print color mode; may shift colors or be rejected online"))
            ch = 4
        } else if model == (kCGImagePropertyColorModelGray as String) {
            add(&m, gImg, "色彩模式", "Color mode", Tx("灰度", "Grayscale"))
            ch = 1
        } else if model == (kCGImagePropertyColorModelLab as String) {
            add(&m, gImg, "色彩模式", "Color mode", Tx.same("Lab"))
        } else {
            add(&m, gImg, "色彩模式", "Color mode", Tx.same("RGB"))
        }
        if alpha { ch += 1 }
        if let depth = dbl(props, kCGImagePropertyDepth), depth > 0 {
            let per = Int(depth)
            if indexed {
                add(&m, gImg, "位深度", "Bit depth", Tx("\(per) 位（调色板）", "\(per)-bit (palette)"))
            } else {
                add(&m, gImg, "位深度", "Bit depth", Tx("\(per * ch) 位（每通道 \(per) 位 × \(ch) 通道）", "\(per * ch)-bit (\(per)-bit × \(ch) channels)"))
            }
        }
        add(&m, gImg, "透明通道", "Alpha channel", alpha ? yes : no)

        if ["gif", "png", "webp"].contains(m.ext) {
            let frames = CGImageSourceGetCount(src)
            if frames > 1 { addS(&m, gImg, "动画帧数", "Animation frames", "\(frames)") }
        }

        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        if let icc = s(props, kCGImagePropertyProfileName) {
            let srgb = icc.range(of: "sRGB", options: .caseInsensitive) != nil || icc.range(of: "IEC61966", options: .caseInsensitive) != nil
            addS(&m, gImg, "色彩配置 (ICC)", "Color profile (ICC)", icc,
                 note: srgb ? nil : Tx("非 sRGB，网页/App 内显示可能偏色", "Not sRGB; colors may shift in browsers/apps"))
        } else if let cs = dbl(exif, kCGImagePropertyExifColorSpace) {
            add(&m, gImg, "色彩空间", "Color space", cs == 1 ? Tx.same("sRGB") : Tx("未校准", "Uncalibrated"))
        } else {
            add(&m, gImg, "色彩配置 (ICC)", "Color profile (ICC)", Tx("无（按 sRGB 显示）", "None (shown as sRGB)"))
        }
    }

    private static func exif(_ m: inout MediaItem, props: [CFString: Any]) {
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any]

        let make = s(tiff, kCGImagePropertyTIFFMake), model = s(tiff, kCGImagePropertyTIFFModel)
        if let model = model {
            if let make = make, !model.lowercased().hasPrefix(make.lowercased()) { addS(&m, gShot, "相机", "Camera", make + " " + model) }
            else { addS(&m, gShot, "相机", "Camera", model) }
        } else { addS(&m, gShot, "相机", "Camera", make) }
        addS(&m, gShot, "镜头", "Lens", s(exif, kCGImagePropertyExifLensModel))

        if var dt = s(exif, kCGImagePropertyExifDateTimeOriginal) ?? s(tiff, kCGImagePropertyTIFFDateTime) {
            let c = Array(dt)
            if c.count >= 19 && c[4] == ":" && c[7] == ":" {
                dt = String(c[0..<4]) + "-" + String(c[5..<7]) + "-" + String(c[8...])
            }
            addS(&m, gShot, "拍摄时间", "Date taken", dt)
        }
        if let et = dbl(exif, kCGImagePropertyExifExposureTime), et > 0 {
            if et < 1 {
                let d = Int((1 / et).rounded())
                add(&m, gShot, "快门速度", "Shutter speed", Tx("1/\(d) 秒", "1/\(d) s"))
            } else {
                add(&m, gShot, "快门速度", "Shutter speed", Tx(n(et) + " 秒", n(et) + " s"))
            }
        }
        if let fn = dbl(exif, kCGImagePropertyExifFNumber), fn > 0 { addS(&m, gShot, "光圈", "Aperture", "f/" + n((fn * 10).rounded() / 10)) }
        if let iso = dbl(exif, kCGImagePropertyExifISOSpeedRatings), iso > 0 { addS(&m, gShot, "ISO", "ISO", "\(Int(iso))") }
        if let fl = dbl(exif, kCGImagePropertyExifFocalLength), fl > 0 {
            let t = n((fl * 10).rounded() / 10) + " mm"
            if let e35 = dbl(exif, kCGImagePropertyExifFocalLenIn35mmFilm), e35 > 0 {
                add(&m, gShot, "焦距", "Focal length", Tx(t + "（等效 \(Int(e35)) mm）", t + " (35mm eq. \(Int(e35)) mm)"))
            } else { addS(&m, gShot, "焦距", "Focal length", t) }
        }
        if let eb = dbl(exif, kCGImagePropertyExifExposureBiasValue) {
            addS(&m, gShot, "曝光补偿", "Exposure bias", (eb > 0 ? "+" : "") + n((eb * 100).rounded() / 100) + " EV")
        }
        if let ep = dbl(exif, kCGImagePropertyExifExposureProgram) {
            let zh = ["未定义", "手动", "程序自动", "光圈优先", "快门优先", "创意程序", "运动模式", "人像模式", "风景模式"]
            let en = ["Not defined", "Manual", "Program AE", "Aperture priority", "Shutter priority", "Creative", "Action", "Portrait", "Landscape"]
            let v = Int(ep)
            if v >= 0 && v < zh.count { add(&m, gShot, "曝光程序", "Exposure program", Tx(zh[v], en[v])) }
        }
        if let mm = dbl(exif, kCGImagePropertyExifMeteringMode) {
            let t: Tx?
            switch Int(mm) {
            case 1: t = Tx("平均测光", "Average")
            case 2: t = Tx("中央重点", "Center-weighted")
            case 3: t = Tx("点测光", "Spot")
            case 4: t = Tx("多点测光", "Multi-spot")
            case 5: t = Tx("评价测光", "Pattern")
            case 6: t = Tx("局部测光", "Partial")
            default: t = nil
            }
            if let t = t { add(&m, gShot, "测光模式", "Metering", t) }
        }
        if let fl = dbl(exif, kCGImagePropertyExifFlash) {
            add(&m, gShot, "闪光灯", "Flash", (Int(fl) & 1) != 0 ? Tx("已闪光", "Fired") : Tx("未闪光", "Not fired"))
        }
        if let wb = dbl(exif, kCGImagePropertyExifWhiteBalance) {
            add(&m, gShot, "白平衡", "White balance", Int(wb) == 0 ? Tx("自动", "Auto") : Tx("手动", "Manual"))
        }
        addS(&m, gShot, "软件", "Software", s(tiff, kCGImagePropertyTIFFSoftware))

        if let o = dbl(props, kCGImagePropertyOrientation) {
            let v = Int(o)
            let zh = ["", "正常", "水平翻转", "旋转 180°", "垂直翻转", "转置", "顺时针旋转 90°", "横向转置", "逆时针旋转 90°"]
            let en = ["", "Normal", "Mirrored", "Rotated 180°", "Flipped", "Transposed", "Rotated 90° CW", "Transversed", "Rotated 90° CCW"]
            if v >= 1 && v <= 8 {
                add(&m, gShot, "EXIF 方向", "EXIF orientation", Tx("\(v)（\(zh[v])）", "\(v) (\(en[v]))"),
                    note: v >= 5 ? Tx("宽高已按旋转后计算", "Width/height shown after rotation") : nil)
            }
        }

        if var lat = dbl(gps, kCGImagePropertyGPSLatitude), var lon = dbl(gps, kCGImagePropertyGPSLongitude), lat != 0 || lon != 0 {
            if s(gps, kCGImagePropertyGPSLatitudeRef) == "S" { lat = -lat }
            if s(gps, kCGImagePropertyGPSLongitudeRef) == "W" { lon = -lon }
            addS(&m, gShot, "GPS 位置", "GPS location", String(format: "%.6f, %.6f", lat, lon),
                 note: Tx("含拍摄位置，对外交付前建议清除", "Contains location; consider stripping before delivery"))
        }
        if var alt = dbl(gps, kCGImagePropertyGPSAltitude) {
            if let r = dbl(gps, kCGImagePropertyGPSAltitudeRef), Int(r) == 1 { alt = -alt }
            addS(&m, gShot, "海拔", "Altitude", n((alt * 10).rounded() / 10) + " m")
        }
    }

    // ======================= 容器（通用） =======================
    static let isoExts = ["mp4", "mov", "m4v", "m4a", "3gp"]

    static func tracks(_ m: inout MediaItem, nv: Int, na: Int, ns: Int, subs: [String]) {
        guard m.kind == .video || na > 1 || ns > 0 else { return }
        var zh = "视频 \(nv) · 音频 \(na) · 字幕 \(ns)", en = "Video \(nv) · Audio \(na) · Subtitle \(ns)"
        if !subs.isEmpty { zh += "（" + subs.joined(separator: ", ") + "）"; en += " (" + subs.joined(separator: ", ") + ")" }
        add(&m, gCont, "轨道", "Tracks", Tx(zh, en),
            note: na > 1 ? Tx("多条音轨，平台通常只取第一条", "Multiple audio tracks; platforms usually use the first") : nil)
    }

    static func moov(_ m: inout MediaItem) {
        guard isoExts.contains(m.ext) else { return }
        let fs = faststart(m.path)
        if fs == 1 { add(&m, gCont, "moov 位置", "moov atom", Tx("文件开头（支持边下边播）", "At start (fast start)")) }
        else if fs == 0 {
            // CMS 上传时会自动修复，所以只作说明，不作警告（v1.0.12）
            add(&m, gCont, "moov 位置", "moov atom", Tx("文件末尾", "At end"),
                note: Tx("上传 CMS 时会自动修复；建议后续做视频时用 faststart 封装", "CMS fixes this automatically on upload; export future videos with faststart"),
                info: true)
        }
    }

    /// MP4/MOV 顶层 box 中 moov 是否在 mdat 之前：1=是，0=否，-1=无法判断。
    static func faststart(_ path: String) -> Int {
        guard let fh = FileHandle(forReadingAtPath: path) else { return -1 }
        defer { try? fh.close() }
        guard let len = try? fh.seekToEnd() else { return -1 }
        var pos: UInt64 = 0
        for _ in 0..<64 {
            if pos + 8 > len { break }
            do { try fh.seek(toOffset: pos) } catch { return -1 }
            guard let hd = try? fh.read(upToCount: 8), hd.count == 8 else { return -1 }
            let b = [UInt8](hd)
            var size = (UInt64(b[0]) << 24) | (UInt64(b[1]) << 16) | (UInt64(b[2]) << 8) | UInt64(b[3])
            let type = String(bytes: b[4..<8], encoding: .ascii) ?? ""
            if type == "moov" { return 1 }
            if type == "mdat" { return 0 }
            if size == 1 {
                guard let x = try? fh.read(upToCount: 8), x.count == 8 else { return -1 }
                size = [UInt8](x).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
            } else if size == 0 { return -1 }
            if size < 8 { return -1 }
            pos += size
        }
        return -1
    }

    static func hdrNote(_ hdr: String?) -> Tx? {
        hdr == nil ? nil : Tx("HDR 素材在不支持的设备上会发灰，投放一般要求 SDR", "HDR may look washed out on SDR devices; ads usually require SDR")
    }

    static func codecTag(_ m: inout MediaItem, _ tag: String) {
        let t = tag.trimmingCharacters(in: .whitespaces)
        guard t.count == 4, !t.hasPrefix("[") else { return }
        addS(&m, gVid, "编码标签", "Codec tag", t,
             note: t == "hev1" ? Tx("苹果设备/Safari 可能无法播放，建议用 hvc1", "May not play on Apple devices/Safari; prefer hvc1") : nil)
    }

    static func pixelFormat(_ m: inout MediaItem, chroma: String?, bits: Int, raw: String?) {
        let v = (chroma != nil ? chroma! + " · " : "") + "\(bits) bit" + (raw != nil ? "  (" + raw! + ")" : "")
        addS(&m, gVid, "像素格式", "Pixel format", v,
             note: chroma == "4:2:2" || chroma == "4:4:4" ? Tx("非 4:2:0，部分平台/手机不支持硬解", "Not 4:2:0; some platforms/phones lack HW decode") : nil)
    }

    static func scan(_ m: inout MediaItem, interlaced: Bool, detail: String?) {
        if interlaced {
            let d = detail != nil ? " (" + detail! + ")" : ""
            add(&m, gVid, "扫描方式", "Scan type", Tx("隔行扫描" + d, "Interlaced" + d),
                note: Tx("隔行素材在手机上会有拉丝，建议去隔行", "Interlacing shows combing on phones; deinterlace"))
        } else {
            add(&m, gVid, "扫描方式", "Scan type", Tx("逐行扫描", "Progressive"))
        }
    }

    static func sar(_ m: inout MediaItem, _ sar: String, dar: String?) {
        addS(&m, gVid, "像素宽高比 (SAR)", "Pixel aspect (SAR)", sar + (dar != nil ? "   ·   DAR " + dar! : ""),
             note: sar != "1:1" ? Tx("非方形像素，显示尺寸与编码尺寸不同", "Non-square pixels; display size differs from coded size") : nil)
    }

    static func rotation(_ m: inout MediaItem, w: Double, h: Double, deg: Int) {
        guard deg != 0 else { return }
        add(&m, gVid, "旋转", "Rotation", Tx(n(w) + " × " + n(h) + " 编码，播放时旋转 \(abs(deg))°", n(w) + " × " + n(h) + " coded, rotated \(abs(deg))° on playback"),
            note: Tx("依赖播放器识别旋转标记，部分平台会显示成横的", "Relies on the rotation flag; some platforms ignore it"))
    }

    // ======================= ffprobe =======================
    private static func str(_ d: [String: Any]?, _ k: String) -> String? {
        guard let v = d?[k] else { return nil }
        if let s = v as? String { return s.isEmpty ? nil : s }
        if let x = v as? NSNumber { return x.stringValue }
        return nil
    }
    private static func num(_ d: [String: Any]?, _ k: String) -> Double? {
        guard let v = d?[k] else { return nil }
        if let x = v as? NSNumber { return x.doubleValue }
        if let s = v as? String { return Double(s) }
        return nil
    }
    private static func frac(_ s: String?) -> Double {
        guard let s = s, !s.isEmpty else { return 0 }
        let p = s.components(separatedBy: "/")
        guard let a = Double(p[0]) else { return 0 }
        var b = 1.0
        if p.count > 1 { guard let bb = Double(p[1]) else { return 0 }; b = bb }
        return b == 0 ? 0 : a / b
    }

    static func ff(_ m: inout MediaItem, fmt: [String: Any]?, streams: [[String: Any]], vs: [String: Any]?, aus: [String: Any]?) {
        // 容器
        let fname = str(fmt, "format_name")
        addS(&m, gCont, "封装格式", "Container format", fname?.hasPrefix("mov,mp4") == true ? "MP4 / MOV (ISO BMFF)" : str(fmt, "format_long_name"))
        let tags = fmt?["tags"] as? [String: Any]
        addS(&m, gCont, "品牌标识", "Major brand", str(tags, "major_brand"))
        addS(&m, gCont, "编码软件", "Encoder", str(tags, "encoder") ?? str(tags, "encoded_by") ?? str(tags, "com.apple.quicktime.software"))
        if let ct = str(tags, "creation_time") {
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let d = iso.date(from: ct) ?? { iso.formatOptions = [.withInternetDateTime]; return iso.date(from: ct) }()
            if let d = d {
                let f = DateFormatter()
                f.locale = Locale(identifier: "en_US_POSIX")
                f.dateFormat = "yyyy-MM-dd HH:mm:ss"
                addS(&m, gCont, "创建时间（元数据）", "Created (metadata)", f.string(from: d))
            }
        }
        var nv = 0, na = 0, ns = 0, cover = 0
        var subs: [String] = []
        for d in streams {
            let t = str(d, "codec_type")
            let disp = d["disposition"] as? [String: Any]
            if t == "video" && num(disp, "attached_pic") == 1 { cover += 1; continue }
            if t == "video" { nv += 1 }
            else if t == "audio" { na += 1 }
            else if t == "subtitle" {
                ns += 1
                let lang = str(d["tags"] as? [String: Any], "language")
                subs.append((str(d, "codec_name") ?? "?") + (lang != nil ? "/" + lang! : ""))
            }
        }
        tracks(&m, nv: nv, na: na, ns: ns, subs: subs)
        if cover > 0 { add(&m, gCont, "内嵌封面", "Embedded cover", yes) }
        moov(&m)

        if let v = vs, m.kind == .video { ffVideo(&m, v) }
        if let a = aus { ffAudio(&m, a) }
    }

    private static func ffVideo(_ m: inout MediaItem, _ vs: [String: Any]) {
        let codec = str(vs, "codec_name")
        let profile = str(vs, "profile")
        var level: String? = nil
        if let l = num(vs, "level"), l > 0 {
            level = codec == "h264" ? n(l / 10) : codec == "hevc" ? n(l / 30) : n(l)
        }
        if profile != nil || level != nil {
            addS(&m, gVid, "Profile / Level", "Profile / Level", (profile ?? "—") + (level != nil ? " @ L" + level! : ""))
        }
        if let tag = str(vs, "codec_tag_string") { codecTag(&m, tag) }

        if let pix = str(vs, "pix_fmt") {
            let chroma: String? = pix.contains("444") ? "4:4:4" : pix.contains("422") ? "4:2:2"
                : (pix.contains("420") || pix.hasPrefix("nv12") || pix.hasPrefix("p010")) ? "4:2:0" : pix.contains("411") ? "4:1:1" : nil
            var bits = 8
            if let b = num(vs, "bits_per_raw_sample"), b > 0 { bits = Int(b) }
            else if pix.contains("10") { bits = 10 }
            else if pix.contains("12") { bits = 12 }
            else if pix.contains("16") { bits = 16 }
            pixelFormat(&m, chroma: chroma, bits: bits, raw: pix)
        }
        switch str(vs, "color_range") {
        case "tv": add(&m, gVid, "色彩范围", "Color range", Tx("有限范围 (Limited / TV)", "Limited (TV)"))
        case "pc": add(&m, gVid, "色彩范围", "Color range", Tx("完整范围 (Full / PC)", "Full (PC)"))
        default: break
        }
        let prim = str(vs, "color_primaries"), trc = str(vs, "color_transfer"), space = str(vs, "color_space")
        if prim != nil || trc != nil || space != nil {
            addS(&m, gVid, "色彩空间", "Color space", colorName(prim) + " / " + colorName(trc) + " / " + colorName(space))
        }
        var hdr: String? = trc == "smpte2084" ? "HDR10 (PQ)" : trc == "arib-std-b67" ? "HLG" : nil
        let sdl = vs["side_data_list"] as? [[String: Any]] ?? []
        for o in sdl {
            if let t = str(o, "side_data_type"), t.range(of: "DOVI", options: .caseInsensitive) != nil {
                hdr = "Dolby Vision" + (hdr != nil ? " + " + hdr! : "")
            }
        }
        addS(&m, gVid, "动态范围", "Dynamic range", hdr ?? "SDR", note: hdrNote(hdr))

        if let fo = str(vs, "field_order") {
            if fo == "progressive" { scan(&m, interlaced: false, detail: nil) }
            else if ["tt", "bb", "tb", "bt"].contains(fo) { scan(&m, interlaced: true, detail: fo) }
        }
        if let s = str(vs, "sample_aspect_ratio"), s != "0:1" {
            let d = str(vs, "display_aspect_ratio")
            sar(&m, s, dar: d == "0:1" ? nil : d)
        }
        var rot = 0
        if let r = num(vs["tags"] as? [String: Any], "rotate") { rot = Int(r) }
        for o in sdl { if let r = num(o, "rotation") { rot = Int(r) } }
        if let w = num(vs, "width"), let h = num(vs, "height") { rotation(&m, w: w, h: h, deg: rot) }

        let rfr = frac(str(vs, "r_frame_rate"))
        if rfr > 0 && rfr < 1000 { addS(&m, gVid, "标称帧率", "Nominal frame rate", n((rfr * 1000).rounded() / 1000) + " fps") }
        if let nf = num(vs, "nb_frames"), nf > 0 { addS(&m, gVid, "总帧数", "Total frames", n(nf)) }
        if let bf = num(vs, "has_b_frames") { add(&m, gVid, "B 帧", "B-frames", bf > 0 ? yes : no) }
    }

    private static func ffAudio(_ m: inout MediaItem, _ a: [String: Any]) {
        addS(&m, gAud, "编码 Profile", "Profile", str(a, "profile"))
        addS(&m, gAud, "声道布局", "Channel layout", str(a, "channel_layout"))
        var bits = num(a, "bits_per_raw_sample")
        if bits == nil || bits! <= 0 { bits = num(a, "bits_per_sample") }
        let sfmt = str(a, "sample_fmt")
        if let b = bits, b > 0 { addS(&m, gAud, "采样位深", "Bit depth", n(b) + " bit" + (sfmt != nil ? "  (" + sfmt! + ")" : "")) }
        else { addS(&m, gAud, "采样格式", "Sample format", sfmt) }
        if let lang = str(a["tags"] as? [String: Any], "language"), lang != "und" { addS(&m, gAud, "语言", "Language", lang) }
        if m.kind == .video, let st = num(a, "start_time"), abs(st) >= 0.05 {
            addS(&m, gAud, "起始偏移", "Start offset", n((st * 1000).rounded()) + " ms",
                 note: abs(st) >= 0.2 ? Tx("音频起点较晚/早，可能音画不同步", "Audio starts late/early; possible A/V offset") : nil)
        }
    }

    static func colorName(_ v: String?) -> String {
        guard let v = v, v != "unknown", v != "reserved" else { return "—" }
        switch v {
        case "bt709": return "BT.709"
        case "bt2020", "bt2020nc", "bt2020c", "bt2020-10", "bt2020-12": return "BT.2020"
        case "smpte170m": return "BT.601 (SMPTE 170M)"
        case "bt470bg": return "BT.601 (BT.470BG)"
        case "smpte2084": return "PQ"
        case "arib-std-b67": return "HLG"
        case "iec61966-2-1": return "sRGB"
        default: return v
        }
    }

    // ======================= AVFoundation =======================
    /// AVFoundation 的色彩常量（如 ITU_R_709_2、SMPTE_ST_2084_PQ）转为易读名称。
    static func avColorName(_ v: String?) -> String {
        guard let v = v, !v.isEmpty else { return "—" }
        if v.contains("2084") { return "PQ" }
        if v.contains("HLG") { return "HLG" }
        if v.contains("709") { return "BT.709" }
        if v.contains("2020") { return "BT.2020" }
        if v.contains("601") || v == "SMPTE_C" || v.contains("EBU") { return "BT.601" }
        if v.contains("P3") { return "Display P3" }
        return v
    }

    static func avContainer(_ m: inout MediaItem, nv: Int, na: Int, ns: Int) {
        if isoExts.contains(m.ext) { addS(&m, gCont, "封装格式", "Container format", "MP4 / MOV (ISO BMFF)") }
        tracks(&m, nv: nv, na: na, ns: ns, subs: [])
        moov(&m)
    }

    static func avVideo(_ m: inout MediaItem, desc: CMFormatDescription, codedW: Double, codedH: Double, rotationDeg: Int, nominalFps: Double?) {
        let ext = CMFormatDescriptionGetExtensions(desc) as? [String: Any] ?? [:]
        let atoms = ext[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms as String] as? [String: Any] ?? [:]

        var chroma: String? = nil
        var bits = 8
        var known = false
        if let d = atoms["avcC"] as? Data, d.count > 3 {
            let b = [UInt8](d)
            let p = Int(b[1])
            let name: String
            switch p {
            case 66: name = "Baseline"
            case 77: name = "Main"
            case 88: name = "Extended"
            case 100: name = "High"
            case 110: name = "High 10"; bits = 10
            case 122: name = "High 4:2:2"; chroma = "4:2:2"; bits = 10
            case 244: name = "High 4:4:4 Predictive"; chroma = "4:4:4"; bits = 10
            default: name = "\(p)"
            }
            if chroma == nil { chroma = "4:2:0" }
            known = true
            addS(&m, gVid, "Profile / Level", "Profile / Level", name + " @ L" + n(Double(b[3]) / 10))
        } else if let d = atoms["hvcC"] as? Data, d.count > 17 {
            let b = [UInt8](d)
            let p = Int(b[1] & 0x1F)
            let name = p == 1 ? "Main" : p == 2 ? "Main 10" : p == 3 ? "Main Still Picture" : p == 4 ? "Rext" : "\(p)"
            addS(&m, gVid, "Profile / Level", "Profile / Level", name + " @ L" + n(Double(b[12]) / 30))
            switch Int(b[16] & 0x03) {
            case 0: chroma = "4:0:0"
            case 2: chroma = "4:2:2"
            case 3: chroma = "4:4:4"
            default: chroma = "4:2:0"
            }
            bits = Int(b[17] & 0x07) + 8
            known = true
        }
        codecTag(&m, MediaProbe.fourCC(CMFormatDescriptionGetMediaSubType(desc)))
        if known { pixelFormat(&m, chroma: chroma, bits: bits, raw: nil) }

        if let full = ext[kCMFormatDescriptionExtension_FullRangeVideo as String] as? Bool {
            add(&m, gVid, "色彩范围", "Color range", full ? Tx("完整范围 (Full / PC)", "Full (PC)") : Tx("有限范围 (Limited / TV)", "Limited (TV)"))
        }
        let prim = ext[kCMFormatDescriptionExtension_ColorPrimaries as String] as? String
        let trc = ext[kCMFormatDescriptionExtension_TransferFunction as String] as? String
        let mat = ext[kCMFormatDescriptionExtension_YCbCrMatrix as String] as? String
        if prim != nil || trc != nil || mat != nil {
            addS(&m, gVid, "色彩空间", "Color space", avColorName(prim) + " / " + avColorName(trc) + " / " + avColorName(mat))
        }
        var hdr: String? = nil
        if let t = trc {
            if t.contains("2084") { hdr = "HDR10 (PQ)" } else if t.contains("HLG") { hdr = "HLG" }
        }
        if atoms["dvcC"] != nil || atoms["dvvC"] != nil { hdr = "Dolby Vision" + (hdr != nil ? " + " + hdr! : "") }
        addS(&m, gVid, "动态范围", "Dynamic range", hdr ?? "SDR", note: hdrNote(hdr))

        if let fc = (ext[kCMFormatDescriptionExtension_FieldCount as String] as? NSNumber)?.intValue {
            scan(&m, interlaced: fc == 2, detail: nil)
        }
        if let par = ext[kCMFormatDescriptionExtension_PixelAspectRatio as String] as? [String: Any],
           let hs = (par[kCMFormatDescriptionKey_PixelAspectRatioHorizontalSpacing as String] as? NSNumber)?.intValue,
           let vsp = (par[kCMFormatDescriptionKey_PixelAspectRatioVerticalSpacing as String] as? NSNumber)?.intValue, hs > 0, vsp > 0 {
            sar(&m, hs == vsp ? "1:1" : "\(hs):\(vsp)", dar: nil)
        }
        rotation(&m, w: codedW, h: codedH, deg: rotationDeg)
    }

    static func avAudio(_ m: inout MediaItem, formatID: String, bitsPerChannel: Int, channels: Int) {
        switch formatID {
        case "aac ", "aacl": addS(&m, gAud, "编码 Profile", "Profile", "LC")
        case "aach": addS(&m, gAud, "编码 Profile", "Profile", "HE-AAC")
        case "aacp": addS(&m, gAud, "编码 Profile", "Profile", "HE-AAC v2")
        default: break
        }
        let layout: String? = channels == 1 ? "mono" : channels == 2 ? "stereo" : channels == 6 ? "5.1" : channels == 8 ? "7.1" : nil
        addS(&m, gAud, "声道布局", "Channel layout", layout)
        if bitsPerChannel > 0 { addS(&m, gAud, "采样位深", "Bit depth", "\(bitsPerChannel) bit") }
    }
}
