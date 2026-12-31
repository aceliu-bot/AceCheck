import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// 文件列表的选中项（1.0.8 从 AppModel 拆出，提高点击响应速度）
@MainActor
final class SelectionModel: ObservableObject {
    static let shared = SelectionModel()
    @Published var ids: Set<UUID> = []
}

/// 主窗口的数据与操作：文件列表、解析队列、当前标准、导出、更新。
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var items: [MediaItem] = []
    /// 选中项放在独立的 SelectionModel 里：点击文件只刷新右侧详情，不触发整个主窗口（含全部表格行）重算
    var selection: Set<UUID> {
        get { SelectionModel.shared.ids }
        set { SelectionModel.shared.ids = newValue }
    }
    @Published var store: StoreData
    /// 当前标准名称；nil = 不比对，仅查看参数
    @Published var currentName: String?
    @Published var pending = 0
    @Published var batchTotal = 0
    @Published var batchDone = 0
    @Published var update: UpdateInfo?
    @Published var updating = false
    /// 手动检查更新进行中（状态栏「检查更新」显示为「正在检查…」）
    @Published var checkingUpdate = false
    @Published var showStandards = false
    @Published var showAbout = false
    @Published var alert: AlertMsg?
    /// CMS 标准已在线更新到的版本（状态栏提示；nil = 本次未更新）
    @Published var cmsNoticeVer: String?

    struct AlertMsg: Identifiable {
        let id = UUID()
        var title: String
        var message: String
    }

    private var pathSet = Set<String>()
    private var queue: [UUID] = []
    private var running = 0
    private let maxConcurrent = 3
    private var generation: [UUID: Int] = [:]

    private init() {
        CmsRemote.applyCache() // CMS 标准：缓存比内置新则先用缓存（离线也有效），再读 standards.json 对齐预设
        store = StandardStore.load()
        let last = store.last
        if let l = last, !l.isEmpty, store.standards.contains(where: { $0.name == l }) { currentName = l }
        else if last == "" { currentName = nil }
        else { currentName = store.standards.first?.name }
    }

    var currentStandard: Standard? {
        guard let n = currentName else { return nil }
        return store.standards.first { $0.name == n }
    }

    func selectStandard(_ name: String?) {
        currentName = name
        store.last = name ?? ""
        StandardStore.save(store)
        reevaluateAll()
    }

    func saveStore() {
        StandardStore.save(store)
        if let n = currentName, !store.standards.contains(where: { $0.name == n }) {
            currentName = store.standards.first?.name
            store.last = currentName ?? ""
            StandardStore.save(store)
        }
        reevaluateAll()
    }

    func reevaluateAll() {
        let s = currentStandard
        for i in items.indices { Checker.evaluate(&items[i], s) }
    }

    // ---------------- 添加文件 ----------------
    func openFilesPanel() {
        let p = NSOpenPanel()
        p.canChooseFiles = true
        p.canChooseDirectories = true
        p.allowsMultipleSelection = true
        p.title = L.t("添加文件或文件夹", "Add files or folders")
        p.prompt = L.t("添加", "Add")
        if p.runModal() == .OK { add(p.urls) }
    }

    func openFolderPanel() {
        let p = NSOpenPanel()
        p.canChooseFiles = false
        p.canChooseDirectories = true
        p.allowsMultipleSelection = true
        p.title = L.t("添加文件夹（含子文件夹）", "Add folders (incl. sub-folders)")
        p.prompt = L.t("添加", "Add")
        if p.runModal() == .OK { add(p.urls) }
    }

    /// 粘贴添加：访达里复制的文件 / 文件夹，或「拷贝为路径名称」得到的路径文字（每行一个）
    func pasteFiles() {
        let pb = NSPasteboard.general
        var urls = (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if urls.isEmpty, let text = pb.string(forType: .string) {
            urls = text.components(separatedBy: .newlines).compactMap { line -> URL? in
                let p = line.trimmingCharacters(in: CharacterSet(charactersIn: " \t'\""))
                if p.hasPrefix("file://") { return URL(string: p) }
                if p.hasPrefix("/") || p.hasPrefix("~/") { return URL(fileURLWithPath: (p as NSString).expandingTildeInPath) }
                return nil
            }
        }
        if urls.isEmpty {
            alert = AlertMsg(title: "AceCheck",
                             message: L.t("剪贴板里没有文件。请先在访达中选中文件或文件夹，按 ⌘C 拷贝，再回到这里粘贴。",
                                          "There are no files on the clipboard. Copy files or folders in Finder (⌘C), then paste them here."))
            return
        }
        let found = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        if found.isEmpty {
            alert = AlertMsg(title: "AceCheck",
                             message: L.t("找不到剪贴板中的文件，可能已被移动或删除。",
                                          "The files on the clipboard can't be found. They may have been moved or deleted."))
            return
        }
        let before = items.count
        alert = nil
        add(found)
        if items.count == before && alert == nil {
            alert = AlertMsg(title: "AceCheck",
                             message: L.t("没有新增文件：这些文件已在列表中，或文件夹里没有支持的文件。",
                                          "Nothing was added: the files are already in the list, or the folder has no supported files."))
        }
    }

    private func enumFiles(_ dir: URL) -> [URL] {
        var out: [URL] = []
        let fm = FileManager.default
        guard let e = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return out }
        for case let u as URL in e {
            if (try? u.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true { out.append(u) }
        }
        return out.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    func add(_ urls: [URL]) {
        var added: [UUID] = []
        var unsupported = 0
        let fm = FileManager.default
        for u in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: u.path, isDirectory: &isDir) else { continue }
            let files = isDir.boolValue ? enumFiles(u) : [u]
            for f in files {
                guard MediaProbe.isSupported(f) else { if !isDir.boolValue { unsupported += 1 }; continue }
                let full = f.standardizedFileURL.resolvingSymlinksInPath()
                guard pathSet.insert(full.path).inserted else { continue }
                let m = MediaItem(url: full)
                items.append(m)
                added.append(m.id)
            }
        }
        if !added.isEmpty {
            if pending == 0 { batchTotal = 0; batchDone = 0 }
            if selection.isEmpty, let first = added.first { selection = [first] }
            enqueue(added)
        }
        if unsupported > 0 && added.isEmpty {
            alert = AlertMsg(title: "AceCheck",
                             message: L.t("没有可检查的文件。支持：图片、音频、视频、字幕（如 mp4、jpg、mp3、srt）。",
                                          "No supported files. Supported: images, audio, video and subtitles (e.g. mp4, jpg, mp3, srt)."))
        }
    }

    private func enqueue(_ ids: [UUID]) {
        for id in ids {
            generation[id, default: 0] += 1
            if let i = items.firstIndex(where: { $0.id == id }) {
                items[i].probed = false
                items[i].state = .pending
                items[i].issues = ""
            }
        }
        pending += ids.count
        batchTotal += ids.count
        queue.append(contentsOf: ids)
        pump()
    }

    private func pump() {
        while running < maxConcurrent, !queue.isEmpty {
            let id = queue.removeFirst()
            guard let item = items.first(where: { $0.id == id }) else { finishOne(); continue }
            let gen = generation[id] ?? 0
            running += 1
            Task.detached(priority: .userInitiated) {
                let result = await MediaProbe.probe(item)
                await MainActor.run { self.probed(result, gen: gen) }
            }
        }
    }

    private func finishOne() {
        pending = max(0, pending - 1)
        batchDone += 1
    }

    private func probed(_ result: MediaItem, gen: Int) {
        running -= 1
        finishOne()
        if generation[result.id] == gen, let i = items.firstIndex(where: { $0.id == result.id }) {
            var m = result
            Checker.evaluate(&m, currentStandard)
            m.thumb = nil; m.thumbSource = nil; m.thumbAt = 0; m.thumbDone = !Thumbs.wanted(m.kind)
            items[i] = m
            if Thumbs.wanted(m.kind) { startThumb(m, gen: gen) }
        }
        pump()
    }

    /// 解析完成后后台生成缩略图（Thumbs 最多 2 路），完成后只更新该文件的缩略图字段。
    private func startThumb(_ m: MediaItem, gen: Int) {
        let id = m.id, path = m.path, kind = m.kind, vs = m.videoStream, cs = m.coverStream, dur = m.num("duration") ?? 0
        Task.detached(priority: .utility) {
            let r = await Thumbs.make(path: path, kind: kind, videoStream: vs, coverStream: cs, duration: dur)
            await MainActor.run {
                guard self.generation[id] == gen, let i = self.items.firstIndex(where: { $0.id == id }) else { return }
                self.items[i].thumb = r.image
                self.items[i].thumbSource = r.source
                self.items[i].thumbAt = r.at
                self.items[i].thumbDone = true
            }
        }
    }

    func recheckAll() {
        guard !items.isEmpty else { return }
        enqueue(items.map { $0.id })
    }

    func recheck(_ ids: Set<UUID>) {
        let list = items.filter { ids.contains($0.id) }.map { $0.id }
        if !list.isEmpty { enqueue(list) }
    }

    func remove(_ ids: Set<UUID>) {
        for m in items where ids.contains(m.id) {
            pathSet.remove(m.path)
            generation[m.id] = -1
        }
        let removedPending = queue.filter { ids.contains($0) }.count
        queue.removeAll { ids.contains($0) }
        pending = max(0, pending - removedPending)
        batchDone += removedPending
        items.removeAll { ids.contains($0.id) }
        selection.subtract(ids)
    }

    func clearAll() {
        remove(Set(items.map { $0.id }))
        batchTotal = 0
        batchDone = 0
    }

    func reveal(_ ids: Set<UUID>) {
        let urls = items.filter { ids.contains($0.id) }.map { $0.url }
        if !urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(urls) }
    }

    func copyInfo(_ ids: Set<UUID>) {
        var lines: [String] = []
        for m in items where ids.contains(m.id) {
            lines.append(m.fileName + "  [" + m.state.text + "]")
            if !m.issues.isEmpty { lines.append("  " + m.issues) }
            for f in Fields.all where f.applies(to: m.kind) {
                if let v = m.get(f.key) { lines.append("  " + f.name + ": " + Fields.display(f, v)) }
            }
            var grp: Tx? = nil
            for x in m.extra {
                if grp != x.group { grp = x.group; lines.append("  [" + x.group.text + "]") }
                lines.append("  " + x.name.text + ": " + x.value.text + (x.note != nil ? (x.noteInfo ? "  · " : "  ⚠ ") + x.note!.text : ""))
            }
            lines.append("  " + m.path)
            lines.append("")
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }

    // ---------------- 统计 ----------------
    func count(_ s: CheckState) -> Int { items.filter { $0.state == s }.count }

    // ---------------- 导出 CSV ----------------
    private static func csv(_ input: String) -> String {
        var s = input
        if let c = s.first, "=+-@".contains(c) { s = "'" + s }
        if s.contains(",") || s.contains("\"") || s.contains("\n") || s.contains("\r") {
            return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return s
    }

    func exportCSV() {
        guard !items.isEmpty else {
            alert = AlertMsg(title: "AceCheck", message: L.t("列表为空，没有可导出的内容。", "The list is empty — nothing to export."))
            return
        }
        let p = NSSavePanel()
        p.title = L.t("导出检查报告", "Export report")
        p.allowedContentTypes = [UTType.commaSeparatedText]
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd_HHmmss"
        p.nameFieldStringValue = L.t("AceCheck报告_", "AceCheck_Report_") + df.string(from: Date()) + ".csv"
        guard p.runModal() == .OK, let url = p.url else { return }

        let keys = ["width", "height", "aspect", "orientation", "dpi", "bitdepth", "duration", "fps", "framemode", "bitrate", "vbitrate", "abitrate",
                    "vcodec", "acodec", "samplerate", "channels", "encoding", "cues", "size_mb"]
        var head = ["#", L.t("文件名", "File name"), L.t("检查结果", "Result"), L.t("问题说明", "Issues"), L.t("类型", "Type"), L.t("格式", "Format")]
        for k in keys { if let f = Fields.get(k) { head.append(f.name + (f.unit.isEmpty ? "" : "(" + f.unit + ")")) } }
        head.append(L.t("检查标准", "Standard"))
        head.append(L.t("文件路径", "Path"))
        var lines = [head.map(AppModel.csv).joined(separator: ",")]
        let std = currentStandard
        for (i, m) in items.enumerated() {
            let stateText = m.state.text.trimmingCharacters(in: CharacterSet(charactersIn: "✔✘⚠ "))
            var row = [String(i + 1), m.fileName, stateText, m.issues, m.kind.name, m.ext]
            for k in keys {
                guard let v = m.get(k), let f = Fields.get(k) else { row.append(""); continue }
                if k == "aspect" {
                    let t = Fields.ratioText(v.double ?? 0)
                    // 防止 Excel 把 9:16 当成时间
                    row.append(t.contains(":") ? "=\"" + t + "\"" : t)
                } else if f.kind == .text {
                    row.append(Fields.textValue(k, v.string))
                } else {
                    row.append(Fields.n(((v.double ?? 0) * 1000).rounded() / 1000))
                }
            }
            row.append(std?.displayName ?? "")
            row.append(m.path)
            lines.append(row.enumerated().map { idx, s in
                // 宽高比公式列不再加单引号
                (idx == 6 + 2 && s.hasPrefix("=\"")) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : AppModel.csv(s)
            }.joined(separator: ","))
        }
        let tf = DateFormatter()
        tf.dateFormat = "yyyy-MM-dd HH:mm:ss"
        lines.append("")
        lines.append(AppModel.csv("AceCheck for Mac v" + AppInfo.version + "  " + tf.string(from: Date()) + "  " + L.t("作者 ", "by ") +
                                  AppInfo.author + " (" + AppInfo.email1 + " / " + AppInfo.email2 + ")"))
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(lines.joined(separator: "\r\n").data(using: .utf8) ?? Data())
        do {
            try data.write(to: url, options: .atomic)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            alert = AlertMsg(title: L.t("导出失败", "Export failed"), message: errText(error))
        }
    }

    // ---------------- 在线更新 ----------------
    func checkUpdate(manual: Bool) {
        if let fake = ProcessInfo.processInfo.environment["ACECHECK_FAKE_UPDATE"], let v = Updater.parseVersion(fake),
           let u = URL(string: "https://github.com/\(AppInfo.updateRepo)/releases") {
            update = UpdateInfo(version: v, tag: "mac-v" + fake, url: u, assetName: "AceCheck_mac_v\(fake).zip", sha256: nil, size: 0, notes: "")
            return
        }
        if manual {
            if checkingUpdate { return }
            checkingUpdate = true
        }
        Task {
            defer { if manual { self.checkingUpdate = false } }
            // CMS物料允收标准：在线获取，比当前新则替换（失败时继续用缓存 / 内置）
            let cms = await CmsRemote.fetch()
            let cmsUpdated = self.acceptCms(cms)
            let cp = Presets.find("cms")
            let cmsLine = "\n\n" + L.t("CMS物料允收标准 ", "CMS Material Acceptance Standard ") + (cp?.ver ?? "") +
                L.t("（更新于 ", " (updated ") + (cp?.updated ?? "") + L.t("）", ")") +
                (cmsUpdated ? L.t("：已在线更新", ": updated online") :
                    cms != nil ? L.t("：已是最新", ": up to date") :
                    L.t("：在线获取失败，使用", ": could not fetch online, using ") +
                    (CmsRemote.source == "builtin" ? L.t("内置版本", "the built-in version") : L.t("本地缓存", "the cached copy")))
            do {
                let u = try await Updater.check()
                self.update = u
                if manual {
                    if let u = u { self.confirmUpdate(u) }
                    else {
                        self.alert = AlertMsg(title: L.t("检查更新", "Check for updates"),
                                              message: L.t("已是最新版本（v\(AppInfo.version)）。", "You're up to date (v\(AppInfo.version)).") + cmsLine)
                    }
                }
            } catch {
                if manual {
                    self.alert = AlertMsg(title: L.t("检查更新", "Check for updates"),
                                          message: L.t("无法检查更新：", "Couldn't check for updates: ") + errText(error) + cmsLine)
                }
            }
        }
    }

    /// CMS 在线标准比当前新：写缓存、替换预设、对齐 standards.json 并重新比对。返回是否更新
    @discardableResult
    func acceptCms(_ c: CmsStd?) -> Bool {
        guard CmsRemote.accept(c), let c = c else { return false }
        var d = store
        if StandardStore.syncPresets(&d) {
            store = d
            StandardStore.save(store)
        }
        reevaluateAll()
        cmsNoticeVer = c.version
        return true
    }

    func confirmUpdate(_ u: UpdateInfo) {
        let a = NSAlert()
        a.messageText = L.t("发现新版本 v\(u.versionText)", "Version \(u.versionText) is available")
        var info = L.t("当前版本 v\(AppInfo.version)。", "You have v\(AppInfo.version).")
        if !u.notes.isEmpty { info += "\n\n" + String(u.notes.prefix(800)) }
        if !Updater.canReplaceSelf {
            info += "\n\n" + L.t("AceCheck 当前不在可写的位置运行（例如直接在「下载」里打开）。请先把 AceCheck 拖到「应用程序」文件夹再更新；或点「下载」手动替换。",
                                 "AceCheck isn't running from a writable location (e.g. straight from Downloads). Move it to Applications first, or click Download and replace it manually.")
        }
        a.informativeText = info
        a.addButton(withTitle: Updater.canReplaceSelf ? L.t("立即更新", "Update now") : L.t("下载", "Download"))
        a.addButton(withTitle: L.t("以后再说", "Later"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
        if !Updater.canReplaceSelf {
            NSWorkspace.shared.open(u.url)
            return
        }
        updating = true
        Task {
            do {
                let app = try await Updater.download(u)
                try Updater.launchReplacer(newApp: app)
                NSApp.terminate(nil)
            } catch {
                self.updating = false
                self.alert = AlertMsg(title: L.t("更新失败", "Update failed"), message: errText(error))
            }
        }
    }
}
