import AVFoundation
import CoreMedia
import Foundation
import ImageIO

/// 媒体参数解析：
/// - 音视频：若能找到 ffprobe（App 内置、Homebrew /opt/homebrew/bin、/usr/local/bin）则优先使用（与 Windows 版相同的 JSON 解析），否则用 macOS 自带的 AVFoundation；
/// - 图片：ImageIO；字幕：自解析。
enum MediaProbe {
    static let imageExt = ["jpg", "jpeg", "png", "bmp", "gif", "tif", "tiff", "webp", "ico", "heic", "heif"]
    static let audioExt = ["mp3", "wav", "aac", "m4a", "flac", "ogg", "wma", "amr", "opus", "aiff", "aif"]
    static let videoExt = ["mp4", "mov", "m4v", "avi", "mkv", "wmv", "flv", "webm", "3gp", "ts", "mts", "m2ts", "mpg", "mpeg"]
    static let subtitleExt = ["srt", "vtt", "ass", "ssa"]

    static func kindOf(ext: String) -> MediaKind {
        let e = ext.lowercased()
        if imageExt.contains(e) { return .image }
        if audioExt.contains(e) { return .audio }
        if videoExt.contains(e) { return .video }
        if subtitleExt.contains(e) { return .subtitle }
        return .unknown
    }

    static func isSupported(_ url: URL) -> Bool { kindOf(ext: url.pathExtension) != .unknown }

    static let ffprobePath: String? = {
        // v1.0.6 起 App 内置精简版 ffprobe（与 Windows 版同一份），参数结果与 Windows 一致
        if let p = FFTools.bundled("ffprobe") { return p }
        let candidates = ["/opt/homebrew/bin/ffprobe", "/usr/local/bin/ffprobe", "/opt/local/bin/ffprobe"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }()

    /// 解析一个文件，返回填好参数的新副本。
    static func probe(_ input: MediaItem) async -> MediaItem {
        var m = input
        m.values = [:]
        m.extra = []
        m.error = nil
        m.source = nil
        m.videoStream = -1; m.coverStream = -1
        let fm = FileManager.default
        if !fm.isReadableFile(atPath: m.path) {
            m.error = Tx("文件不存在或无法访问", "File not found or not accessible")
            m.probed = true
            return m
        }
        if let a = try? fm.attributesOfItem(atPath: m.path), let n = a[.size] as? NSNumber { m.size = n.int64Value }
        m.values["format"] = .text(m.ext)
        m.values["size_mb"] = .num(Double(m.size) / 1048576.0)

        switch m.kind {
        case .image:
            probeImage(&m)
        case .subtitle:
            probeSubtitle(&m)
        case .audio, .video:
            var ok = false
            if let ff = ffprobePath { ok = await probeFf(&m, ff) }
            if !ok {
                do { try await probeAV(&m) } catch {
                    if m.error == nil {
                        m.error = Tx("macOS 无法解析此格式（可安装 ffmpeg：brew install ffmpeg，安装后 AceCheck 会自动使用 ffprobe）",
                                     "macOS can't read this format (install ffmpeg via `brew install ffmpeg`; AceCheck then uses ffprobe automatically)")
                    }
                }
            }
        case .unknown:
            break
        }

        if let w = m.num("width"), let h = m.num("height"), w > 0, h > 0 {
            m.values["aspect"] = .num(w / h)
            m.values["shortside"] = .num(min(w, h))
            m.values["orientation"] = .text(w > h ? "landscape" : (w < h ? "portrait" : "square"))
        }
        if m.kind == .video, m.get("vbitrate") == nil, let br = m.num("bitrate") {
            let est = br - (m.num("abitrate") ?? 0)
            if est > 0 { m.values["vbitrate"] = .num(est.rounded()) }
        }

        let missing: Bool
        switch m.kind {
        case .video: missing = m.get("width") == nil && m.get("duration") == nil
        case .audio: missing = m.get("duration") == nil && m.get("samplerate") == nil
        case .subtitle: missing = m.get("encoding") == nil
        default: missing = m.get("width") == nil
        }
        if missing && m.error == nil {
            m.error = Tx("无法读取媒体参数（文件可能损坏，或格式不受支持）", "Unable to read media parameters (file may be damaged or unsupported)")
        }
        MediaExtra.fileInfo(&m)
        m.probed = true
        return m
    }

    // ---------------- 图片 ----------------
    static func probeImage(_ m: inout MediaItem) {
        guard let src = CGImageSourceCreateWithURL(m.url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return }
        guard var w = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              var h = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue else { return }
        if let o = (props[kCGImagePropertyOrientation] as? NSNumber)?.intValue, o >= 5 && o <= 8 { swap(&w, &h) }
        m.values["width"] = .num(w)
        m.values["height"] = .num(h)
        if let dpi = (props[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue, dpi > 0 {
            m.values["dpi"] = .num((dpi * 10).rounded() / 10)
        }
        // 色深 = 每通道位数 × 通道数（与 Windows 的 24 / 32 位一致）
        if let depth = (props[kCGImagePropertyDepth] as? NSNumber)?.doubleValue, depth > 0 {
            let model = props[kCGImagePropertyColorModel] as? String ?? "RGB"
            let alpha = (props[kCGImagePropertyHasAlpha] as? NSNumber)?.boolValue ?? false
            var ch: Double = 3
            if model == (kCGImagePropertyColorModelGray as String) { ch = 1 }
            else if model == (kCGImagePropertyColorModelCMYK as String) { ch = 4 }
            if alpha { ch += 1 }
            if let png = props[kCGImagePropertyPNGDictionary] as? [CFString: Any],
               let t = (png["ColorType" as CFString] as? NSNumber)?.intValue, t == 3 {
                ch = 1 // 调色板 PNG
            }
            m.values["bitdepth"] = .num(depth * ch)
        }
        m.source = Tx("macOS 图像解码", "macOS ImageIO")
        MediaExtra.image(&m, src: src, props: props)
    }

    // ---------------- 字幕 ----------------
    private static let srtTime = try! NSRegularExpression(
        pattern: #"(\d{1,2}:)?(\d{1,2}):(\d{1,2})[,.](\d{1,3})\s*-->\s*(\d{1,2}:)?(\d{1,2}):(\d{1,2})[,.](\d{1,3})"#)

    static func probeSubtitle(_ m: inout MediaItem) {
        guard let b = try? Data(contentsOf: m.url) else {
            m.error = Tx("文件不存在或无法访问", "File not found or not accessible")
            return
        }
        let bytes = [UInt8](b)
        var enc: String
        var text: String
        if bytes.count >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF {
            enc = "UTF-8"; m.values["bom"] = .text("yes")
            text = String(decoding: bytes[3...], as: UTF8.self)
        } else if bytes.count >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE {
            enc = "UTF-16 LE"; text = String(data: Data(bytes[2...]), encoding: .utf16LittleEndian) ?? ""
        } else if bytes.count >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF {
            enc = "UTF-16 BE"; text = String(data: Data(bytes[2...]), encoding: .utf16BigEndian) ?? ""
        } else if bytes.count >= 4 && bytes[1] == 0 && bytes[3] == 0 && bytes[0] != 0 {
            enc = "UTF-16 LE"; text = String(data: b, encoding: .utf16LittleEndian) ?? ""
        } else if bytes.count >= 4 && bytes[0] == 0 && bytes[2] == 0 && bytes[1] != 0 {
            enc = "UTF-16 BE"; text = String(data: b, encoding: .utf16BigEndian) ?? ""
        } else if let s = String(data: b, encoding: .utf8) {
            text = s
            enc = bytes.contains(where: { $0 >= 0x80 }) ? "UTF-8" : "ASCII"
        } else {
            enc = "ANSI/GBK"
            let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
            text = String(data: b, encoding: gb) ?? String(decoding: b, as: UTF8.self)
        }
        m.values["encoding"] = .text(enc)
        m.source = Tx("字幕文本解析", "Subtitle parser")

        var cues = 0
        var last = 0.0
        if m.ext == "ass" || m.ext == "ssa" {
            for line in text.components(separatedBy: "\n") {
                let t = line.trimmingCharacters(in: .whitespaces)
                guard t.lowercased().hasPrefix("dialogue:") else { continue }
                cues += 1
                let p = t.components(separatedBy: ",")
                if p.count > 2 { let tt = assTime(p[2]); if tt > last { last = tt } }
            }
        } else {
            let ns = text as NSString
            for mt in srtTime.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                cues += 1
                func g(_ i: Int) -> String? {
                    let r = mt.range(at: i)
                    return r.location == NSNotFound ? nil : ns.substring(with: r)
                }
                var t = 0.0
                if let hh = g(5) { t += (Double(hh.replacingOccurrences(of: ":", with: "")) ?? 0) * 3600 }
                t += (Double(g(6) ?? "0") ?? 0) * 60 + (Double(g(7) ?? "0") ?? 0)
                let ms = (g(8) ?? "0").padding(toLength: 3, withPad: "0", startingAt: 0)
                t += (Double(ms) ?? 0) / 1000
                if t > last { last = t }
            }
        }
        m.values["cues"] = .num(Double(cues))
        if last > 0 { m.values["duration"] = .num(last) }
        if cues == 0 { m.error = Tx("未识别到字幕条目，请检查文件内容", "No subtitle cues found; please check the file") }
    }

    private static func assTime(_ s: String) -> Double {
        let p = s.trimmingCharacters(in: .whitespaces).components(separatedBy: ":")
        guard p.count == 3, let h = Double(p[0]), let mi = Double(p[1]), let se = Double(p[2]) else { return 0 }
        return h * 3600 + mi * 60 + se
    }

    // ---------------- AVFoundation ----------------
    static func fourCC(_ v: FourCharCode) -> String {
        let chars = [24, 16, 8, 0].map { Character(UnicodeScalar(UInt8((v >> UInt32($0)) & 0xFF))) }
        return String(chars)
    }

    static func probeAV(_ m: inout MediaItem) async throws {
        let asset = AVURLAsset(url: m.url)
        let duration = try await asset.load(.duration)
        let vtracks = try await asset.loadTracks(withMediaType: .video)
        let atracks = try await asset.loadTracks(withMediaType: .audio)
        if vtracks.isEmpty && atracks.isEmpty { throw AceError("无音视频轨道", "No audio or video tracks") }
        m.source = Tx("macOS AVFoundation", "macOS AVFoundation")
        let stracks = (try? await asset.loadTracks(withMediaType: .subtitle)) ?? []
        MediaExtra.avContainer(&m, nv: vtracks.count, na: atracks.count, ns: stracks.count)

        let dur = duration.seconds
        if dur.isFinite && dur > 0 {
            m.values["duration"] = .num(dur)
            m.values["bitrate"] = .num((Double(m.size) * 8 / dur / 1000).rounded())
        }

        if m.kind == .video, let v = vtracks.first {
            var codedW = 0.0, codedH = 0.0, rotDeg = 0
            if let size = try? await v.load(.naturalSize) {
                var w = Double(size.width), h = Double(size.height)
                codedW = w.rounded(); codedH = h.rounded()
                if let t = try? await v.load(.preferredTransform) {
                    let angle = atan2(Double(t.b), Double(t.a))
                    rotDeg = Int((angle * 180 / Double.pi).rounded())
                    if abs(abs(angle) - Double.pi / 2) < 0.01 { swap(&w, &h) }
                }
                if w > 0 { m.values["width"] = .num(w.rounded()) }
                if h > 0 { m.values["height"] = .num(h.rounded()) }
            }
            var avg = 0.0
            if let fr = try? await v.load(.nominalFrameRate), fr > 0 {
                avg = Double(fr)
                m.values["fps"] = .num((avg * 1000).rounded() / 1000)
            }
            if let rate = try? await v.load(.estimatedDataRate), rate > 0 {
                m.values["vbitrate"] = .num((Double(rate) / 1000).rounded())
            }
            if let descs = try? await v.load(.formatDescriptions), let d = descs.first {
                m.values["vcodec"] = .text(videoCodecName(fourCC(CMFormatDescriptionGetMediaSubType(d))))
                MediaExtra.avVideo(&m, desc: d, codedW: codedW, codedH: codedH, rotationDeg: rotDeg, nominalFps: avg > 0 ? avg : nil)
            }
            // 帧率模式：与 ffprobe 的 avg_frame_rate / r_frame_rate 对比方式相同（基础帧率取最常见的帧时长）
            if avg > 0, let base = baseFrameRate(v), base > 0 {
                m.values["framemode"] = .text(abs(avg - base) / base > 0.01 ? "VFR" : "CFR")
            }
            if atracks.isEmpty { m.values["acodec"] = .text("none") }
        }

        if let a = atracks.first {
            if let descs = try? await a.load(.formatDescriptions), let d = descs.first {
                if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(d)?.pointee {
                    if asbd.mSampleRate > 0 { m.values["samplerate"] = .num(asbd.mSampleRate) }
                    if asbd.mChannelsPerFrame > 0 { m.values["channels"] = .num(Double(asbd.mChannelsPerFrame)) }
                    m.values["acodec"] = .text(audioCodecFromFourCC(fourCC(asbd.mFormatID)))
                    MediaExtra.avAudio(&m, formatID: fourCC(asbd.mFormatID), bitsPerChannel: Int(asbd.mBitsPerChannel), channels: Int(asbd.mChannelsPerFrame))
                } else {
                    m.values["acodec"] = .text(audioCodecFromFourCC(fourCC(CMFormatDescriptionGetMediaSubType(d))))
                }
            }
            if let rate = try? await a.load(.estimatedDataRate), rate > 0 {
                m.values["abitrate"] = .num((Double(rate) / 1000).rounded())
            }
            if m.kind == .audio, m.get("bitrate") == nil, let ab = m.num("abitrate") { m.values["bitrate"] = .num(ab) }
        }
    }

    /// 统计每帧时长，取出现最多的时长换算为基础帧率（相当于 ffprobe 的 r_frame_rate）。
    private static func baseFrameRate(_ track: AVAssetTrack) -> Double? {
        guard track.canProvideSampleCursors,
              let cursor = track.makeSampleCursorAtFirstSampleInDecodeOrder() else { return nil }
        var counts: [Int64: Int] = [:]
        var n = 0
        var prev: Int64? = nil
        var timescale: Int32 = 0
        repeat {
            let d = cursor.currentSampleDuration
            if d.isValid && d.value > 0 {
                if timescale == 0 { timescale = d.timescale }
                let v = d.timescale == timescale ? d.value : Int64((d.seconds * Double(timescale)).rounded())
                if let p = prev { counts[p, default: 0] += 1 } // 跳过最后一帧（常被截断）
                prev = v
            }
            n += 1
        } while n < 300_000 && cursor.stepInDecodeOrder(byCount: 1) == 1
        guard timescale > 0, let mode = counts.max(by: { $0.value < $1.value })?.key, mode > 0 else { return nil }
        return Double(timescale) / Double(mode)
    }

    static func videoCodecName(_ c: String) -> String {
        let k = c.trimmingCharacters(in: .whitespaces).lowercased()
        switch k {
        case "h264", "avc1", "avc", "x264", "avc3": return "H.264"
        case "hevc", "h265", "hvc1", "hev1", "x265": return "H.265"
        case "mp4v", "mpeg4", "xvid", "divx", "fmp4", "dx50": return "MPEG-4"
        case "vp90", "vp9", "vp09": return "VP9"
        case "vp80", "vp8", "vp08": return "VP8"
        case "av01", "av1": return "AV1"
        case "wmv3", "wmv2", "wmv1", "wvc1", "wmv9": return "WMV"
        case "mjpg", "mjpeg", "jpeg": return "MJPEG"
        case "mpeg2video", "mpg2", "mp2v": return "MPEG-2"
        case "prores", "apcn", "apch", "apcs", "apco", "ap4h", "ap4x": return "ProRes"
        default: return c.trimmingCharacters(in: .whitespaces).uppercased()
        }
    }

    static func audioCodecFromFourCC(_ c: String) -> String {
        switch c {
        case "aac ", "aach", "aacp", "aacl", "aace", "aacf", "aacg", "aacs", "mp4a": return "AAC"
        case ".mp3": return "MP3"
        case ".mp2": return "MP2"
        case "lpcm", "sowt", "twos", "in24", "in32", "fl32", "fl64", "raw ": return "PCM"
        case "alac": return "ALAC"
        case "flac": return "FLAC"
        case "opus": return "Opus"
        case "ac-3": return "AC-3"
        case "ec-3": return "E-AC-3"
        case "samr", "sawb": return "AMR"
        default: return c.trimmingCharacters(in: .whitespaces).uppercased()
        }
    }

    static func audioCodecName(_ c: String) -> String {
        let k = c.trimmingCharacters(in: .whitespaces).lowercased()
        if k.hasPrefix("pcm_") { return "PCM" }
        switch k {
        case "aac", "mp4a": return "AAC"
        case "mp3", "mp3float": return "MP3"
        case "flac": return "FLAC"
        case "opus": return "Opus"
        case "vorbis": return "Vorbis"
        case "ac3": return "AC-3"
        case "eac3": return "E-AC-3"
        case "wmav1", "wmav2", "wmapro": return "WMA"
        case "amr_nb", "amr_wb", "amrnb", "amrwb": return "AMR"
        case "alac": return "ALAC"
        case "mp2": return "MP2"
        default: return c.trimmingCharacters(in: .whitespaces).uppercased()
        }
    }

    // ---------------- ffprobe（可选） ----------------
    private static func runProcess(_ exe: String, _ args: [String], timeout: TimeInterval) async -> Data? {
        await withCheckedContinuation { (cont: CheckedContinuation<Data?, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: exe)
                p.arguments = args
                let out = Pipe()
                p.standardOutput = out
                p.standardError = FileHandle.nullDevice
                do { try p.run() } catch { cont.resume(returning: nil); return }
                let timer = DispatchWorkItem { if p.isRunning { p.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
                let data = out.fileHandleForReading.readDataToEndOfFile() // 超时会被 terminate，管道随之关闭
                p.waitUntilExit()
                timer.cancel()
                cont.resume(returning: p.terminationStatus == 0 ? data : nil)
            }
        }
    }

    private static func num(_ d: [String: Any]?, _ k: String) -> Double? {
        guard let v = d?[k] else { return nil }
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) }
        return nil
    }

    private static func str(_ d: [String: Any]?, _ k: String) -> String? {
        guard let v = d?[k] else { return nil }
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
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

    static func probeFf(_ m: inout MediaItem, _ ff: String) async -> Bool {
        guard let data = await runProcess(ff, ["-v", "quiet", "-print_format", "json", "-show_format", "-show_streams", m.path], timeout: 60),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        let fmt = root["format"] as? [String: Any]
        let streams = root["streams"] as? [[String: Any]] ?? []
        var vs: [String: Any]? = nil, aus: [String: Any]? = nil
        for d in streams {
            let type = str(d, "codec_type")
            if type == "video" {
                let idx = num(d, "index").map { Int($0) } ?? -1
                if let disp = d["disposition"] as? [String: Any], num(disp, "attached_pic") == 1 {
                    if m.coverStream < 0 { m.coverStream = idx }
                    continue
                }
                if vs != nil { continue }
                vs = d
                m.videoStream = idx
            } else if type == "audio" && aus == nil {
                aus = d
            }
        }
        if fmt == nil && vs == nil && aus == nil { return false }
        m.source = Tx.same("ffprobe")

        var dur = num(fmt, "duration")
        if dur == nil { dur = num(vs, "duration") }
        if dur == nil { dur = num(aus, "duration") }
        if let d = dur, d > 0 { m.values["duration"] = .num(d) }
        if let br = num(fmt, "bit_rate"), br > 0 { m.values["bitrate"] = .num((br / 1000).rounded()) }

        if m.kind == .video, let v = vs {
            var w = num(v, "width"), h = num(v, "height")
            var rot = 0
            if let r = num(v["tags"] as? [String: Any], "rotate") { rot = Int(r) }
            if let sdl = v["side_data_list"] as? [[String: Any]] {
                for o in sdl { if let r = num(o, "rotation") { rot = Int(r) } }
            }
            if abs(rot) % 180 == 90 { swap(&w, &h) }
            if let w = w, w > 0 { m.values["width"] = .num(w) }
            if let h = h, h > 0 { m.values["height"] = .num(h) }
            let avg = frac(str(v, "avg_frame_rate")), rfr = frac(str(v, "r_frame_rate"))
            let fps = avg > 0 ? avg : rfr
            if fps > 0 { m.values["fps"] = .num((fps * 1000).rounded() / 1000) }
            if avg > 0 && rfr > 0 { m.values["framemode"] = .text(abs(avg - rfr) / rfr > 0.01 ? "VFR" : "CFR") }
            if let vc = str(v, "codec_name") { m.values["vcodec"] = .text(videoCodecName(vc)) }
            if let vbr = num(v, "bit_rate"), vbr > 0 { m.values["vbitrate"] = .num((vbr / 1000).rounded()) }
            if aus == nil { m.values["acodec"] = .text("none") }
        }
        if let a = aus {
            if let ac = str(a, "codec_name") { m.values["acodec"] = .text(audioCodecName(ac)) }
            if let sr = num(a, "sample_rate"), sr > 0 { m.values["samplerate"] = .num(sr) }
            if let ch = num(a, "channels"), ch > 0 { m.values["channels"] = .num(ch) }
            if let abr = num(a, "bit_rate"), abr > 0 {
                m.values["abitrate"] = .num((abr / 1000).rounded())
                if m.get("bitrate") == nil { m.values["bitrate"] = .num((abr / 1000).rounded()) }
            }
        }
        if m.values.count > 2 { MediaExtra.ff(&m, fmt: fmt, streams: streams, vs: vs, aus: aus) }
        return m.values.count > 2
    }
}
