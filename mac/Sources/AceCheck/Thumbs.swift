import AppKit
import Foundation
import ImageIO
import SwiftUI

/// App 内置的精简版 ffmpeg / ffprobe（Contents/Resources，tools/ffmin 编译，与 Windows 版同一份源码和组件）。
/// 首次使用时复制到 ~/Library/Application Support/AceCheck/bin 并去掉 com.apple.quarantine：
/// 下载来的 App 里的命令行程序带隔离属性，直接运行可能被系统拦截；App 在只读的随机路径（App Translocation）里时也无法就地修改。
enum FFTools {
    static func bundled(_ name: String) -> String? {
        let fm = FileManager.default
        guard let src = Bundle.main.resourceURL?.appendingPathComponent(name).path, fm.fileExists(atPath: src) else { return nil }
        if let sup = try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true) {
            let dir = sup.appendingPathComponent("AceCheck/bin", isDirectory: true)
            let dst = dir.appendingPathComponent(name).path
            func size(_ p: String) -> Int64 { ((try? fm.attributesOfItem(atPath: p))?[.size] as? NSNumber)?.int64Value ?? -1 }
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                if !fm.fileExists(atPath: dst) || size(dst) != size(src) || !sameFile(src, dst) {
                    if fm.fileExists(atPath: dst) { try fm.removeItem(atPath: dst) }
                    try fm.copyItem(atPath: src, toPath: dst)
                }
                removexattr(dst, "com.apple.quarantine", 0)
                chmod(dst, 0o755)
                if fm.isExecutableFile(atPath: dst) { return dst }
            } catch { }
        }
        removexattr(src, "com.apple.quarantine", 0)
        return fm.isExecutableFile(atPath: src) ? src : nil
    }

    /// 内容是否相同（新版本 App 带了新的同大小程序时也要更新副本）：比较前 64KB 和后 64KB。
    private static func sameFile(_ a: String, _ b: String) -> Bool {
        guard let fa = FileHandle(forReadingAtPath: a), let fb = FileHandle(forReadingAtPath: b) else { return false }
        defer { try? fa.close(); try? fb.close() }
        if fa.readData(ofLength: 65536) != fb.readData(ofLength: 65536) { return false }
        let ea = fa.seekToEndOfFile(), eb = fb.seekToEndOfFile()
        if ea != eb { return false }
        let off = ea > 65536 ? ea - 65536 : 0
        fa.seek(toFileOffset: off); fb.seek(toFileOffset: off)
        return fa.readDataToEndOfFile() == fb.readDataToEndOfFile()
    }

    static let ffmpeg: String? = bundled("ffmpeg")
}

/// 文件列表缩略图（与 Windows 版 Thumbs.cs、CMS 审核窗口同一规则）：
/// 视频：自带封面(attached_pic) → 前 scanSeconds 秒按每秒 scanFps 帧扫描（缩到 160 宽，signalstats），
///       第一帧「非纯色帧」（Y/U/V 的 10%–90% 分位范围最大值 ≥ minRange）→ 都没有取中间帧；ffmpeg 命令与 CMS 相同。
/// 图片：原图缩略（按 EXIF 方向）；音频 / 字幕：画格式图标。显示框 64×40，铺满裁切；最多 2 路同时生成。
enum Thumbs {
    static var scanSeconds = 10, scanFps = 2, minRange = 24
    static let boxW: CGFloat = 64, boxH: CGFloat = 40

    struct Result { var image: NSImage?; var source: String?; var at: Double }

    static func wanted(_ k: MediaKind) -> Bool { k == .video || k == .image }

    private static let queue: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 2
        q.qualityOfService = .utility
        return q
    }()

    static func make(path: String, kind: MediaKind, videoStream: Int, coverStream: Int, duration: Double) async -> Result {
        await withCheckedContinuation { (cont: CheckedContinuation<Result, Never>) in
            queue.addOperation {
                cont.resume(returning: makeSync(path: path, kind: kind, videoStream: videoStream, coverStream: coverStream, duration: duration))
            }
        }
    }

    private static func makeSync(path: String, kind: MediaKind, videoStream: Int, coverStream: Int, duration: Double) -> Result {
        var r = Result(image: nil, source: nil, at: 0)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("AceCheck_thumbs/" + UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        if kind == .image {
            r.image = load(URL(fileURLWithPath: path))
            if r.image == nil, FFTools.ffmpeg != nil,
               run(tmp, ["-hide_banner", "-y", "-loglevel", "error", "-i", path, "-frames:v", "1", "-vf", "scale='min(960,iw)':-2", "-q:v", "2", "img.jpg"]) == 0 {
                r.image = load(tmp.appendingPathComponent("img.jpg"))
            }
            if r.image != nil { r.source = "image" }
            return r
        }
        guard kind == .video, FFTools.ffmpeg != nil else { return r }
        var ok = false
        if coverStream >= 0 {
            ok = run(tmp, ["-hide_banner", "-y", "-loglevel", "error", "-i", path, "-map", "0:\(coverStream)", "-frames:v", "1", "-q:v", "2", "cover.jpg"]) == 0
            if ok { r.source = "embedded" }
        }
        if !ok && videoStream >= 0 {
            // 1.0.7 省 CPU：先只算第 1 个取样帧（t=0），不是纯色帧就直接用；否则再扫完整前 scanSeconds 秒（结果与一次扫完相同）
            let scan = ["-hide_banner", "-loglevel", "error", "-t", String(scanSeconds), "-i", path, "-map", "0:\(videoStream)", "-an",
                        "-vf", "fps=\(scanFps),scale=160:-2,signalstats,metadata=print:file=stats.txt"]
            let statsURL = tmp.appendingPathComponent("stats.txt")
            var found: Double? = nil
            _ = run(tmp, scan + ["-frames:v", "1", "-f", "null", "-"])
            if let s = try? String(contentsOf: statsURL, encoding: .utf8), pickCoverTime(s, minRange: minRange) == 0 { found = 0 }
            if found == nil {
                try? FileManager.default.removeItem(at: statsURL)
                _ = run(tmp, scan + ["-f", "null", "-"])
                found = pickCoverTime((try? String(contentsOf: statsURL, encoding: .utf8)) ?? "", minRange: minRange)
            }
            if let at = found { r.at = at; r.source = "frame" }
            else { r.at = duration > 0 ? (duration / 2 * 100).rounded() / 100 : 1; r.source = "fallback" }
            var args = ["-hide_banner", "-y", "-loglevel", "error"]
            if r.at > 0 { args += ["-ss", String(r.at)] }
            ok = run(tmp, args + ["-i", path, "-map", "0:\(videoStream)", "-frames:v", "1", "-q:v", "2", "cover.jpg"]) == 0
        }
        r.image = ok ? load(tmp.appendingPathComponent("cover.jpg")) : nil
        if r.image == nil { r.source = nil }
        return r
    }

    /// CMS mediaFormat.ts pickCoverTime 的移植。
    static func pickCoverTime(_ stats: String, minRange: Int) -> Double? {
        var time: Double? = nil
        var values: [String: Double] = [:]
        func flush() -> Double? {
            guard let t = time else { return nil }
            func v(_ k: String) -> Double { values[k] ?? 0 }
            let range = max(v("YHIGH") - v("YLOW"), v("UHIGH") - v("ULOW"), v("VHIGH") - v("VLOW"))
            return range >= Double(minRange) ? t : nil
        }
        for line in stats.split(separator: "\n", omittingEmptySubsequences: false) {
            if let r = line.range(of: "pts_time:") {
                if let hit = flush() { return hit }
                let rest = line[r.upperBound...].prefix { "0123456789.".contains($0) }
                time = Double(rest)
                values = [:]
                continue
            }
            if let r = line.range(of: "lavfi.signalstats.") {
                let kv = line[r.upperBound...].split(separator: "=", maxSplits: 1)
                if kv.count == 2, let d = Double(kv[1].prefix { "0123456789.".contains($0) }) { values[String(kv[0])] = d }
            }
        }
        return flush()
    }

    private static func run(_ dir: URL, _ args: [String]) -> Int32 {
        guard let ff = FFTools.ffmpeg else { return -1 }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: ff)
        // 单线程（结果与多线程逐位相同），每路最多占 1 个 CPU 核，并以后台优先级运行
        p.arguments = ["-threads", "1", "-filter_threads", "1"] + args
        p.qualityOfService = .utility
        p.currentDirectoryURL = dir   // stats.txt / cover.jpg 用相对路径
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        let timer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: timer)
        p.waitUntilExit()
        timer.cancel()
        return p.terminationStatus
    }

    /// ImageIO 缩略（最长边 320，按 EXIF 方向转正）。
    private static func load(_ url: URL) -> NSImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 320,
                                     kCGImageSourceCreateThumbnailWithTransform: true]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    static func describe(_ m: MediaItem) -> String? {
        guard wanted(m.kind) else { return nil }
        if !m.thumbDone { return L.t("正在生成缩略图…", "Generating thumbnail…") }
        switch m.thumbSource {
        case "embedded": return L.t("缩略图：视频自带的封面", "Thumbnail: the video's embedded cover")
        case "frame":
            let s = Fields.n(m.thumbAt)
            return m.thumbAt <= 0 ? L.t("缩略图：第一帧", "Thumbnail: first frame")
                : L.t("缩略图：第 \(s) 秒（跳过了开头的纯色画面）", "Thumbnail: at \(s) s (solid-color opening skipped)")
        case "fallback": return L.t("缩略图：中间帧（开头 \(scanSeconds) 秒都是纯色画面）", "Thumbnail: middle frame (the first \(scanSeconds) s are solid color)")
        case "image": return nil
        default:
            if m.kind == .video && FFTools.ffmpeg == nil { return L.t("缩略图：缺少 ffmpeg", "Thumbnail: ffmpeg is missing") }
            return L.t("无法生成缩略图", "Couldn't generate a thumbnail")
        }
    }
}

/// 列表里的缩略图框（64×40，同 CMS 审核窗口）。
struct ThumbView: View {
    let item: MediaItem
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        Group {
            if let img = item.thumb {
                Image(nsImage: img).resizable().scaledToFill()
                    .frame(width: Thumbs.boxW, height: Thumbs.boxH).clipped()
                    .overlay(shape.stroke(Color.black.opacity(0.11), lineWidth: 1))
            } else if Thumbs.wanted(item.kind) {
                ZStack {
                    Color(red: 241 / 255, green: 245 / 255, blue: 249 / 255)
                    Image(systemName: item.kind == .image ? "photo" : "video")
                        .font(.system(size: 13)).foregroundColor(Color(red: 148 / 255, green: 163 / 255, blue: 184 / 255))
                }
            } else {
                ZStack {
                    LinearGradient(colors: badgeColors, startPoint: .topLeading, endPoint: .bottomTrailing)
                    VStack(spacing: 1) {
                        Image(systemName: item.kind == .audio ? "music.note" : item.kind == .subtitle ? "captions.bubble" : "doc")
                            .font(.system(size: 10, weight: .semibold))
                        Text(item.ext.uppercased()).font(.system(size: 9, weight: .bold)).lineLimit(1)
                    }.foregroundColor(.white)
                }
            }
        }
        .frame(width: Thumbs.boxW, height: Thumbs.boxH)
        .clipShape(shape)
        .help(Thumbs.describe(item) ?? item.path)
    }

    private var badgeColors: [Color] {
        switch item.kind {
        case .audio: return [Color(red: 167 / 255, green: 139 / 255, blue: 250 / 255), Color(red: 124 / 255, green: 58 / 255, blue: 237 / 255)]
        case .subtitle: return [Color(red: 251 / 255, green: 191 / 255, blue: 36 / 255), Color(red: 217 / 255, green: 119 / 255, blue: 6 / 255)]
        default: return [Color(red: 148 / 255, green: 163 / 255, blue: 184 / 255), Color(red: 71 / 255, green: 85 / 255, blue: 105 / 255)]
        }
    }
}
