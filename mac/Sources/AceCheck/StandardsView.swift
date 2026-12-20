import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 标准管理：左侧标准列表，右侧规则。默认只读，点「编辑」进入编辑模式；预设标准只能「另存为新标准」。
@MainActor
struct StandardsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model = AppModel.shared
    @ObservedObject var lang = Lang.shared

    @State private var selectedID: UUID?
    @State private var editing = false
    @State private var draft = Standard()
    @State private var draftIsNew = false
    @State private var kindFilter: String = "all"

    var standards: [Standard] { model.store.standards }

    var selected: Standard? {
        guard let id = selectedID else { return nil }
        return standards.first { $0.id == id }
    }

    /// 正在显示的标准：编辑时是草稿
    var shown: Standard? { editing ? draft : selected }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                sidebar.frame(width: 220)
                Divider()
                detail.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            HStack {
                Text(L.t("修改会立即保存；关闭窗口后按当前标准重新检查。", "Changes are saved immediately; files are re-checked when you close this window."))
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                Button(L.t("完成", "Done")) {
                    if editing && !confirmDiscard() { return }
                    model.saveStore()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        // 宽度必须小于主窗口最小宽度（1060），否则 sheet 比父窗口宽时两侧内容会被裁掉
        .frame(minWidth: 980, idealWidth: 1100, maxWidth: .infinity, minHeight: 600, idealHeight: 700, maxHeight: .infinity)
        .onAppear {
            selectedID = standards.first(where: { $0.name == model.currentName })?.id ?? standards.first?.id
        }
    }

    // ---------------- 左侧列表 ----------------
    var sidebar: some View {
        VStack(spacing: 0) {
            List(selection: Binding(get: { selectedID }, set: { if !editing { selectedID = $0 } })) {
                ForEach(standards) { s in
                    HStack(spacing: 6) {
                        Image(systemName: s.isPreset ? "lock.doc" : "doc.text")
                            .foregroundColor(s.isPreset ? Palette.primary : .secondary)
                        Text(s.displayName).lineLimit(1)
                        Spacer(minLength: 2)
                        if !s.version.isEmpty {
                            Text(s.version).font(.system(size: 10, weight: .semibold)).foregroundColor(.secondary)
                        }
                        if s.name == model.currentName {
                            Image(systemName: "checkmark").foregroundColor(Palette.pass).font(.system(size: 11, weight: .bold))
                        }
                    }
                    .tag(s.id as UUID?)
                }
            }
            .disabled(editing)
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Button { newStandard() } label: { Label(L.t("新建", "New"), systemImage: "plus") }
                    Button { duplicate() } label: { Label(L.t("复制", "Duplicate"), systemImage: "plus.square.on.square") }
                        .disabled(selected == nil)
                }
                HStack(spacing: 6) {
                    Button { deleteSelected() } label: { Label(L.t("删除", "Delete"), systemImage: "trash") }
                        .disabled(selected == nil)
                    Menu {
                        ForEach(Presets.all, id: \.id) { p in
                            let exists = standards.contains { $0.presetId == p.id }
                            Button((exists ? L.t("重置：", "Reset: ") : L.t("添加：", "Add: ")) + L.t(p.nameZh, p.nameEn)) { applyPreset(p) }
                        }
                    } label: { Label(L.t("预设", "Presets"), systemImage: "wand.and.stars") }
                    .fixedSize()
                }
                HStack(spacing: 6) {
                    Menu {
                        Button(L.t("导入标准…", "Import…")) { importStandards() }
                        Divider()
                        Button(L.t("导出所选标准…", "Export selected…")) { if let s = selected { exportStandards([s]) } }
                            .disabled(selected == nil)
                        Button(L.t("导出全部标准…", "Export all…")) { exportStandards(standards) }
                    } label: { Label(L.t("导入/导出", "Import/Export"), systemImage: "arrow.up.arrow.down") }
                    .fixedSize()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .controlSize(.small)
            .labelStyle(.titleAndIcon)
            .padding(10)
            .disabled(editing)
        }
    }

    // ---------------- 右侧详情 ----------------
    @ViewBuilder
    var detail: some View {
        if let s = shown {
            VStack(alignment: .leading, spacing: 10) {
                if editing {
                    HStack(spacing: 8) {
                        Image(systemName: "pencil.circle.fill").foregroundColor(Palette.warn)
                        Text((draft.isPreset
                              ? L.t("正在编辑预设标准：预设不能覆盖，请「另存为新标准」。", "Editing a preset: presets can't be overwritten — use “Save as new”.")
                              : L.t("编辑模式：修改后点「保存」。", "Edit mode: click “Save” when you're done."))
                             + L.t(" 规则有改动时请同时升级版本号（如 V2.1 → V2.2）。", " Raise the version when the rules change (e.g. V2.1 → V2.2)."))
                            .font(.system(size: 12))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Palette.warnBg))
                }
                headerArea(s)
                rulesArea(s)
            }
            .padding(16)
        } else {
            Text(L.t("没有标准，点「新建」或从「预设」添加。", "No standards. Click “New” or add one from Presets."))
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// 顶部信息区（紧凑两行，与 Windows 一致）：[CMS Logo │] 名称 …… [按钮] / 版本·更新日期·说明
    @ViewBuilder
    func headerArea(_ s: Standard) -> some View {
        HStack(alignment: .center, spacing: 14) {
            if StandardExport.isCms(s) {
                // CMS 标准显示 CMS Logo（书架图形 + CMS 字样，与导出页眉同一份绘制），右侧竖分隔线
                CmsLogoView(height: 30)
                Divider().frame(height: 44)
            }
            if editing { editHeader(s) } else { viewHeader(s) }
        }
    }

    @ViewBuilder
    func editHeader(_ s: Standard) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField(L.t("标准名称", "Standard name"), text: $draft.name)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 15, weight: .semibold))
                    .frame(minWidth: 160)
                if !draft.isPreset {
                    Button(L.t("保存", "Save")) { save(asNew: false) }.buttonStyle(.borderedProminent).tint(Palette.primary)
                        .fixedSize()
                }
                Button(L.t("另存为新标准", "Save as new")) { save(asNew: true) }.fixedSize()
                Button(L.t("取消编辑", "Cancel")) { _ = confirmDiscard(force: true) }.fixedSize()
            }
            HStack(spacing: 8) {
                Text(L.t("版本", "Version")).font(.system(size: 12)).foregroundColor(.secondary)
                TextField("V1.0", text: $draft.version)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                Text(L.t("说明", "Description")).font(.system(size: 12)).foregroundColor(.secondary)
                    .padding(.leading, 8)
                TextField(L.t("说明（可选）", "Description (optional)"), text: $draft.description)
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    @ViewBuilder
    func viewHeader(_ s: Standard) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(s.displayName).font(.system(size: 17, weight: .semibold)).textSelection(.enabled)
                    .lineLimit(1)
                if !s.version.isEmpty {
                    Text(s.version).font(.system(size: 11, weight: .bold)).textSelection(.enabled)
                        .padding(.horizontal, 7).padding(.vertical, 1)
                        .background(Capsule().fill(Palette.primary)).foregroundColor(.white)
                }
                if s.isPreset {
                    Text(L.t("预设", "Preset")).font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(Palette.tipBg)).foregroundColor(Palette.tip)
                }
                Spacer(minLength: 8)
                if s.name != model.currentName {
                    Button(L.t("设为当前标准", "Use this standard")) { model.selectStandard(s.name) }.fixedSize()
                }
                Menu {
                    Section(L.t("下载标准为", "Download as")) {
                        ForEach(ExportFormat.allCases) { f in
                            Button { download(s, f) } label: { Label(f.label, systemImage: f.icon) }
                        }
                    }
                } label: { Label(L.t("下载标准", "Download"), systemImage: "arrow.down.circle") }
                .fixedSize()
                Button { startEdit() } label: { Label(L.t("编辑", "Edit"), systemImage: "pencil") }
                    .buttonStyle(.borderedProminent).tint(Palette.primary).fixedSize()
            }
            // 第 2 行：更新日期（CMS 预设附来源：内置 / CMS 在线同步 / 本地缓存）+ 说明，单行显示，完整内容见悬停提示
            HStack(spacing: 18) {
                if !s.updatedAt.isEmpty {
                    Text(L.t("更新于 ", "Updated ") + s.updatedAt + (s.presetId == "cms" ? "  ·  " + CmsRemote.sourceText : ""))
                        .font(.system(size: 11)).foregroundColor(.secondary).fixedSize()
                }
                if !s.displayDescription.isEmpty {
                    HStack(spacing: 8) {
                        Text(L.t("说明", "Description")).font(.system(size: 11)).foregroundColor(.secondary)
                        Text(s.displayDescription).font(.system(size: 12)).textSelection(.enabled)
                            .lineLimit(1).truncationMode(.tail).help(s.displayDescription)
                    }
                }
            }
        }
    }

    func visibleIndices(_ s: Standard) -> [Int] {
        s.rules.indices.filter { kindFilter == "all" || s.rules[$0].kind == kindFilter }
    }

    @ViewBuilder
    func rulesArea(_ s: Standard) -> some View {
        HStack {
            Picker("", selection: $kindFilter) {
                Text(L.t("全部", "All")).tag("all")
                ForEach(MediaKind.ordered, id: \.self) { k in
                    Text(k.name + " (\(s.rules.filter { $0.kind == k.key }.count))").tag(k.key)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 520)
            Spacer(minLength: 8)
            if editing {
                Button { addRule() } label: { Label(L.t("添加规则", "Add rule"), systemImage: "plus") }
                    .fixedSize()
            }
        }
        // 表头
        HStack(spacing: Col.gap) {
            Text("").frame(width: Col.check)
            Text(L.t("类型", "Type")).frame(width: Col.kind, alignment: .leading)
            Text(L.t("参数", "Field")).frame(width: Col.field, alignment: .leading)
            Text(L.t("条件", "Condition")).frame(width: Col.op, alignment: .leading)
            Text(L.t("标准值", "Value")).frame(minWidth: Col.value, maxWidth: .infinity, alignment: .leading)
            Text(L.t("级别", "Level")).frame(width: Col.level, alignment: .leading)
            Text(L.t("适用条件（可选）", "Applies when")).frame(width: Col.when, alignment: .leading)
            if editing { Text("").frame(width: Col.del) }
        }
        .lineLimit(1)
        .font(.system(size: 11.5, weight: .semibold))
        .foregroundColor(.secondary)
        .padding(.horizontal, 8)

        ScrollView {
            LazyVStack(spacing: 0) {
                if editing {
                    ForEach($draft.rules) { $r in
                        if kindFilter == "all" || r.kind == kindFilter {
                            let rid = r.id
                            RuleEditRow(rule: $r, onDelete: { deleteRule(id: rid) })
                                .padding(.horizontal, 8)
                                .padding(.top, 5)
                                .padding(.bottom, 14)
                            Divider()
                        }
                    }
                } else {
                    ForEach(s.rules.filter { kindFilter == "all" || $0.kind == kindFilter }) { r in
                        RuleViewRow(rule: r)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                            .contextMenu {
                                Button(L.t("复制标准值", "Copy value")) { copyText(r.value) }
                                Button(L.t("复制本行", "Copy row")) { copyText(RuleViewRow.cells(r).joined(separator: "\t")) }
                                Button(L.t("复制全部规则（含表头）", "Copy all rules (with header)")) { copyAll(s) }
                            }
                        Divider()
                    }
                }
                if visibleIndices(s).isEmpty {
                    Text(L.t("没有规则", "No rules")).foregroundColor(.secondary).padding(20)
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.2)))
    }

    // ---------------- 操作 ----------------
    func startEdit() {
        guard let s = selected else { return }
        draft = s
        draftIsNew = false
        editing = true
    }

    /// 放弃编辑。force=true 表示用户点了取消；返回 true 表示可以继续（已放弃）。
    @discardableResult
    func confirmDiscard(force: Bool = false) -> Bool {
        guard editing else { return true }
        let changed = draftIsNew || draft != selected
        if changed && !force {
            let a = NSAlert()
            a.messageText = L.t("放弃未保存的修改？", "Discard unsaved changes?")
            a.addButton(withTitle: L.t("放弃", "Discard"))
            a.addButton(withTitle: L.t("继续编辑", "Keep editing"))
            if a.runModal() != .alertFirstButtonReturn { return false }
        }
        editing = false
        draftIsNew = false
        return true
    }

    func uniqueName(_ base: String) -> String {
        var name = base
        var n = 2
        while standards.contains(where: { $0.name == name }) { name = base + " (\(n))"; n += 1 }
        return name
    }

    func newStandard() {
        var s = Standard()
        s.name = uniqueName(L.t("新标准", "New standard"))
        s.version = "V1.0"
        draft = s
        draftIsNew = true
        editing = true
    }

    func duplicate() {
        guard var s = selected else { return }
        s.id = UUID()
        s.name = uniqueName(s.displayName + L.t(" 副本", " copy"))
        s.presetId = nil
        if s.description == selected?.description { s.description = selected?.displayDescription ?? "" }
        draft = s
        draftIsNew = true
        editing = true
    }

    func validateDraft(name: String, excluding id: UUID?) -> String? {
        let n = name.trimmingCharacters(in: .whitespaces)
        if n.isEmpty { return L.t("请填写标准名称。", "Please enter a name.") }
        if standards.contains(where: { $0.name == n && $0.id != id }) {
            return L.t("已有同名标准“\(n)”。", "A standard named “\(n)” already exists.")
        }
        for (i, r) in draft.rules.enumerated() {
            if let err = Checker.validate(r) {
                let f = Fields.get(r.field)?.name ?? r.field
                return L.t("第 \(i + 1) 条规则（\(f)）：", "Rule \(i + 1) (\(f)): ") + err
            }
        }
        return nil
    }

    func save(asNew: Bool) {
        var s = draft
        if asNew {
            guard let name = promptName(L.t("另存为新标准", "Save as new standard"),
                                        uniqueName(draft.displayName + L.t(" 副本", " copy"))) else { return }
            s.name = name
            s.id = UUID()
            if let p = s.preset, p.isBuiltinDesc(s.description) { s.description = L.t(p.descZh, p.descEn) }
            s.presetId = nil
        }
        s.name = s.name.trimmingCharacters(in: .whitespaces)
        s.version = Standard.normVersion(s.version)
        if let err = validateDraft(name: s.name, excluding: (asNew || draftIsNew) ? nil : s.id) {
            showError(err)
            return
        }
        for i in s.rules.indices {
            if let w = s.rules[i].when, let c = try? Checker.condCanonical(w) { s.rules[i].when = c.isEmpty ? nil : c }
            s.rules[i].value = s.rules[i].value.trimmingCharacters(in: .whitespaces)
        }
        if asNew || draftIsNew {
            model.store.standards.append(s)
        } else if let idx = model.store.standards.firstIndex(where: { $0.id == s.id }) {
            let oldName = model.store.standards[idx].name
            model.store.standards[idx] = s
            if model.currentName == oldName { model.currentName = s.name; model.store.last = s.name }
        }
        StandardStore.save(model.store)
        selectedID = s.id
        editing = false
        draftIsNew = false
    }

    // ---------------- 复制 / 下载 ----------------
    func copyText(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }

    func copyAll(_ s: Standard) {
        var lines = [RuleViewRow.header.joined(separator: "\t")]
        for r in s.rules { lines.append(RuleViewRow.cells(r).joined(separator: "\t")) }
        copyText(lines.joined(separator: "\n"))
    }

    func download(_ s: Standard, _ f: ExportFormat) {
        let panel = NSSavePanel()
        panel.title = L.t("下载标准", "Download standard")
        panel.allowedContentTypes = [f.utType]
        panel.nameFieldStringValue = StandardExport.fileBase(s) + "." + f.ext
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try StandardExport.save(s, f, to: url)
        } catch {
            showError(L.t("下载失败：", "Download failed: ") + errText(error))
            return
        }
        let a = NSAlert()
        a.messageText = L.t("已保存：", "Saved: ") + url.lastPathComponent
        a.informativeText = L.t("要现在打开吗？", "Open it now?")
        a.addButton(withTitle: L.t("打开", "Open"))
        a.addButton(withTitle: L.t("在 Finder 中显示", "Show in Finder"))
        a.addButton(withTitle: L.t("关闭", "Close"))
        switch a.runModal() {
        case .alertFirstButtonReturn: NSWorkspace.shared.open(url)
        case .alertSecondButtonReturn: NSWorkspace.shared.activateFileViewerSelecting([url])
        default: break
        }
    }

    func addRule() {
        var r = Rule()
        r.kind = kindFilter == "all" ? "video" : kindFilter
        r.field = Fields.forKind(MediaKind.from(key: r.kind)).first?.key ?? "format"
        draft.rules.append(r)
    }

    func deleteRule(id: UUID) {
        draft.rules.removeAll { $0.id == id }
    }

    func deleteSelected() {
        guard let s = selected else { return }
        let a = NSAlert()
        a.messageText = L.t("删除标准“\(s.displayName)”？", "Delete “\(s.displayName)”?")
        a.informativeText = s.isPreset ? L.t("预设标准可以随时从「预设」菜单重新添加。", "Presets can be added back from the Presets menu.")
            : L.t("此操作无法撤销。", "This can't be undone.")
        a.alertStyle = .warning
        a.addButton(withTitle: L.t("删除", "Delete"))
        a.addButton(withTitle: L.t("取消", "Cancel"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
        model.store.standards.removeAll { $0.id == s.id }
        if model.currentName == s.name { model.currentName = model.store.standards.first?.name; model.store.last = model.currentName ?? "" }
        StandardStore.save(model.store)
        selectedID = model.store.standards.first?.id
    }

    func applyPreset(_ p: Preset) {
        if let idx = model.store.standards.firstIndex(where: { $0.presetId == p.id }) {
            let a = NSAlert()
            a.messageText = L.t("把“\(L.t(p.nameZh, p.nameEn))”重置为默认规则？", "Reset “\(L.t(p.nameZh, p.nameEn))” to its default rules?")
            a.addButton(withTitle: L.t("重置", "Reset"))
            a.addButton(withTitle: L.t("取消", "Cancel"))
            guard a.runModal() == .alertFirstButtonReturn else { return }
            let oldName = model.store.standards[idx].name
            var s = p.create()
            s.id = model.store.standards[idx].id
            model.store.standards[idx] = s
            if model.currentName == oldName { model.currentName = s.name; model.store.last = s.name }
            selectedID = s.id
        } else {
            var s = p.create()
            s.name = uniqueName(s.name)
            model.store.standards.append(s)
            selectedID = s.id
        }
        StandardStore.save(model.store)
    }

    func importStandards() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let list = try StandardStore.importFile(url)
            if list.isEmpty { showError(L.t("文件里没有标准。", "No standards found in the file.")); return }
            var lastID: UUID?
            for var s in list {
                // 版本号与本程序内置预设不同 → 当作普通标准，避免加载时被内置规则覆盖
                if let p = s.preset, p.ver != s.version { s.presetId = nil }
                s.name = uniqueName(s.name)
                model.store.standards.append(s)
                lastID = s.id
            }
            StandardStore.save(model.store)
            selectedID = lastID
            showInfo(L.t("已导入 \(list.count) 个标准。", "Imported \(list.count) standard(s)."))
        } catch {
            showError(L.t("导入失败：", "Import failed: ") + errText(error))
        }
    }

    func exportStandards(_ list: [Standard]) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType.json]
        panel.nameFieldStringValue = (list.count == 1 ? list[0].displayName : "AceCheck_standards") + ".json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try StandardStore.export(list, to: url) } catch { showError(L.t("导出失败：", "Export failed: ") + errText(error)) }
    }

    func promptName(_ title: String, _ initial: String) -> String? {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = L.t("请输入新标准的名称：", "Name for the new standard:")
        let tf = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        tf.stringValue = initial
        a.accessoryView = tf
        a.addButton(withTitle: L.t("保存", "Save"))
        a.addButton(withTitle: L.t("取消", "Cancel"))
        a.window.initialFirstResponder = tf
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        let s = tf.stringValue.trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? nil : s
    }

    func showError(_ msg: String) {
        let a = NSAlert()
        a.alertStyle = .warning
        a.messageText = L.t("无法保存", "Can't continue")
        a.informativeText = msg
        a.addButton(withTitle: L.t("确定", "OK"))
        a.runModal()
    }

    func showInfo(_ msg: String) {
        let a = NSAlert()
        a.messageText = msg
        a.addButton(withTitle: L.t("确定", "OK"))
        a.runModal()
    }
}

/// 规则表格列宽（表头与行共用）。总宽须能放进 980 宽的标准管理窗口。
enum Col {
    static let gap: CGFloat = 6
    static let check: CGFloat = 22
    static let kind: CGFloat = 82
    static let field: CGFloat = 132
    static let op: CGFloat = 92
    static let value: CGFloat = 90
    static let level: CGFloat = 82
    static let when: CGFloat = 150
    static let del: CGFloat = 22
}

/// 只读规则行
struct RuleViewRow: View {
    let rule: Rule

    /// 复制用：表头与单元格（制表符分隔后可直接粘贴到 Excel）
    static var header: [String] {
        [L.t("启用", "Enabled"), L.t("媒体类型", "Media"), L.t("参数", "Field"), L.t("条件", "Condition"),
         L.t("标准值", "Value"), L.t("级别", "Level"), L.t("适用条件", "When")]
    }

    static func cells(_ r: Rule) -> [String] {
        [r.enabled ? L.t("是", "Yes") : L.t("否", "No"), MediaKind.from(key: r.kind).name, Fields.get(r.field)?.name ?? r.field,
         Ops.name(r.op), r.value, Ops.levelName(r.level), Checker.condDisplay(r.when)]
    }

    var body: some View {
        let f = Fields.get(rule.field)
        let value = Checker.expectText(Rule(rule.kind, rule.field, rule.op, rule.value)).replacingOccurrences(of: Ops.symbol(rule.op) + " ", with: "")
        let when = Checker.condDisplay(rule.when)
        HStack(spacing: Col.gap) {
            Image(systemName: rule.enabled ? "checkmark.square.fill" : "square")
                .foregroundColor(rule.enabled ? Palette.primary : .secondary)
                .frame(width: Col.check)
            Text(MediaKind.from(key: rule.kind).name).frame(width: Col.kind, alignment: .leading)
            Text(f?.name ?? rule.field).frame(width: Col.field, alignment: .leading)
            Text(Ops.name(rule.op)).frame(width: Col.op, alignment: .leading)
            Text(value)
                .frame(minWidth: Col.value, maxWidth: .infinity, alignment: .leading)
                .help(value)
            Text(Ops.levelName(rule.level))
                .foregroundColor(rule.recommended ? Palette.tip : .primary)
                .frame(width: Col.level, alignment: .leading)
            Text(when).foregroundColor(.secondary).frame(width: Col.when, alignment: .leading).help(when)
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .font(.system(size: 12.5))
        .opacity(rule.enabled ? 1 : 0.5)
    }
}

/// 可编辑规则行
struct RuleEditRow: View {
    @Binding var rule: Rule
    let onDelete: () -> Void

    var body: some View {
        let kind = MediaKind.from(key: rule.kind)
        let fields = Fields.forKind(kind)
        let f = Fields.get(rule.field)
        HStack(spacing: Col.gap) {
            Toggle("", isOn: $rule.enabled).labelsHidden().frame(width: Col.check)
            Picker("", selection: Binding(get: { rule.kind }, set: { k in
                rule.kind = k
                let fs = Fields.forKind(MediaKind.from(key: k))
                if !fs.contains(where: { $0.key == rule.field }) { rule.field = fs.first?.key ?? "format" }
            })) {
                ForEach(MediaKind.ordered, id: \.self) { k in Text(k.name).tag(k.key) }
            }
            .labelsHidden().frame(width: Col.kind)
            Picker("", selection: Binding(get: { rule.field }, set: { k in
                rule.field = k
                if let nf = Fields.get(k) {
                    if nf.kind == .text && [Ops.ge, Ops.le, Ops.between].contains(rule.op) { rule.op = Ops.eq }
                    if nf.kind != .text && rule.op == Ops.contains { rule.op = Ops.eq }
                }
            })) {
                ForEach(fields) { fd in Text(fd.name).tag(fd.key) }
            }
            .labelsHidden().frame(width: Col.field)
            Picker("", selection: $rule.op) {
                ForEach(Ops.all.filter { op in
                    guard let f = f else { return true }
                    if f.kind == .text { return op != Ops.ge && op != Ops.le && op != Ops.between }
                    return op != Ops.contains
                }, id: \.self) { op in Text(Ops.name(op)).tag(op) }
            }
            .labelsHidden().frame(width: Col.op)
            TextField(f?.example ?? "", text: $rule.value)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: Col.value, maxWidth: .infinity)
                .help(f?.example ?? "")
            Picker("", selection: $rule.level) {
                Text(Ops.levelName("required")).tag("required")
                Text(Ops.levelName("recommended")).tag("recommended")
            }
            .labelsHidden().frame(width: Col.level)
            TextField(L.t("如 短边 ≥ 1080", "e.g. shortside >= 1080"), text: Binding(get: { rule.when ?? "" }, set: { rule.when = $0.isEmpty ? nil : $0 }))
                .textFieldStyle(.roundedBorder)
                .frame(width: Col.when)
            Button(action: onDelete) { Image(systemName: "minus.circle.fill").foregroundColor(Palette.fail) }
                .buttonStyle(.plain)
                .frame(width: Col.del)
                .help(L.t("删除此规则", "Delete this rule"))
        }
        .font(.system(size: 12.5))
        .overlay(alignment: .bottomLeading) {
            if let err = Checker.validate(rule), !rule.value.isEmpty {
                Text(err).font(.system(size: 10.5)).foregroundColor(Palette.fail).offset(x: 130, y: 12).lineLimit(1)
            }
        }
    }
}
