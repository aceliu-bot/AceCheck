import AppKit
import SwiftUI

/// 状态胶囊（合格 / 不合格 …）
struct StatePill: View {
    let state: CheckState

    var colors: (Color, Color) {
        switch state {
        case .pass: return (Palette.pass, Palette.passBg)
        case .advice: return (Palette.tip, Palette.tipBg)
        case .fail, .error: return (Palette.fail, Palette.failBg)
        case .warn: return (Palette.warn, Palette.warnBg)
        case .none, .pending: return (Palette.grayFg, Palette.grayBg)
        }
    }

    var body: some View {
        Text(state.text)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundColor(colors.0)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Capsule().fill(colors.1))
            .lineLimit(1)
    }
}

@MainActor
struct MainView: View {
    @ObservedObject var model = AppModel.shared
    @ObservedObject var lang = Lang.shared
    @State private var sortOrder: [KeyPathComparator<MediaItem>] = []
    @State private var dropTargeted = false

    var sortedItems: [MediaItem] {
        sortOrder.isEmpty ? model.items : model.items.sorted(using: sortOrder)
    }

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                listPane
                    .frame(minWidth: 520, idealWidth: 760, maxWidth: .infinity, maxHeight: .infinity)
                DetailHost()
                    .frame(minWidth: 320, idealWidth: 400, maxWidth: 640, maxHeight: .infinity)
            }
            Divider()
            StatusBar()
        }
        .toolbar { toolbarContent }
        .navigationTitle("AceCheck")
        .sheet(isPresented: $model.showStandards) {
            StandardsView()
        }
        .sheet(isPresented: $model.showAbout) {
            AboutView()
        }
        .alert(item: $model.alert) { a in
            Alert(title: Text(a.title), message: Text(a.message), dismissButton: .default(Text(L.t("确定", "OK"))))
        }
        .onChange(of: lang.zh) { _ in model.reevaluateAll() }
    }

    /// 表格选中绑定直接读写 SelectionModel，主视图不订阅它：点击时表格不必整体重算
    var selectionBinding: Binding<Set<UUID>> {
        Binding(get: { SelectionModel.shared.ids }, set: { SelectionModel.shared.ids = $0 })
    }

    // ---------------- 文件列表 ----------------
    @ViewBuilder
    var listPane: some View {
        ZStack {
            Table(sortedItems, selection: selectionBinding, sortOrder: $sortOrder) {
                TableColumn(L.t("文件名", "File name"), value: \MediaItem.fileName) { m in
                    // v1.0.6 缩略图放在文件名前（表格已满 10 列，不另加列），规则同 CMS 审核窗口，见 Thumbs.swift
                    HStack(spacing: 8) {
                        ThumbView(item: m)
                        Text(m.fileName).lineLimit(1).help(m.path)
                    }
                    .padding(.vertical, 2)
                }
                .width(min: 210, ideal: 290)
                TableColumn(L.t("检查结果", "Result"), value: \MediaItem.stateRank) { m in
                    StatePill(state: m.state)
                }
                .width(min: 90, ideal: 120)
                TableColumn(L.t("问题说明", "Issues")) { m in
                    Text(m.issues).lineLimit(1).foregroundColor(.secondary).help(m.issues)
                }
                .width(min: 120, ideal: 260)
                TableColumn(L.t("类型", "Type"), value: \MediaItem.kindSort) { m in
                    Text(m.typeText).lineLimit(1)
                }
                .width(min: 70, ideal: 95)
                TableColumn(L.t("分辨率", "Resolution"), value: \MediaItem.sortPixels) { m in
                    Text(m.resolutionText).monospacedDigit()
                }
                .width(min: 70, ideal: 90)
                TableColumn(L.t("时长", "Duration"), value: \MediaItem.sortDuration) { m in
                    Text(m.durationText).monospacedDigit()
                }
                .width(min: 55, ideal: 70)
                TableColumn(L.t("帧率", "FPS"), value: \MediaItem.sortFps) { m in
                    Text(m.fpsText).monospacedDigit()
                }
                .width(min: 40, ideal: 55)
                TableColumn(L.t("码率", "Bitrate"), value: \MediaItem.sortBitrate) { m in
                    Text(m.bitrateText).monospacedDigit()
                }
                .width(min: 60, ideal: 80)
                TableColumn(L.t("编码", "Codec")) { m in
                    Text(m.codecText).lineLimit(1)
                }
                .width(min: 60, ideal: 100)
                TableColumn(L.t("大小", "Size"), value: \MediaItem.sortSize) { m in
                    Text(m.sizeText).monospacedDigit()
                }
                .width(min: 60, ideal: 75)
            }
            .contextMenu(forSelectionType: UUID.self) { ids in
                if !ids.isEmpty {
                    Button(L.t("在访达中显示", "Show in Finder")) { model.reveal(ids) }
                    Button(L.t("复制参数", "Copy details")) { model.copyInfo(ids) }
                    Button(L.t("重新解析", "Re-analyze")) { model.recheck(ids) }
                    Divider()
                    Button(L.t("从列表移除", "Remove from list")) { model.remove(ids) }
                    Divider()
                }
                Button(L.t("粘贴文件", "Paste files")) { model.pasteFiles() }
            } primaryAction: { ids in
                model.reveal(ids)
            }
            .onDeleteCommand { model.remove(model.selection) }

            if model.items.isEmpty { emptyState }
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Palette.primary, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.add(urls)
            return true
        } isTargeted: { dropTargeted = $0 }
    }

    var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.and.arrow.down.on.square")
                .font(.system(size: 44, weight: .light))
                .foregroundColor(Palette.primary.opacity(0.8))
            Text(L.t("拖拽或粘贴文件、文件夹到这里", "Drop or paste files or folders here"))
                .font(.title3.weight(.semibold))
            Text(L.t("⌘V 粘贴 · 支持图片、音频、视频、字幕；添加后自动检查", "⌘V to paste · images, audio, video & subtitles — checked as soon as they're added"))
                .foregroundColor(.secondary)
            HStack(spacing: 10) {
                Button { model.openFilesPanel() } label: { Label(L.t("添加文件", "Add files"), systemImage: "plus") }
                    .buttonStyle(.borderedProminent)
                    .tint(Palette.primary)
                Button { model.openFolderPanel() } label: { Label(L.t("添加文件夹", "Add folder"), systemImage: "folder.badge.plus") }
            }
            .controlSize(.large)
            .padding(.top, 4)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor))
        .contextMenu { Button(L.t("粘贴文件", "Paste files")) { model.pasteFiles() } }
    }

    // ---------------- 工具栏 ----------------
    @ToolbarContentBuilder
    var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { model.openFilesPanel() } label: { Label(L.t("添加文件", "Add files"), systemImage: "plus") }
                .help(L.t("添加文件 (⌘O)", "Add files (⌘O)"))
            Button { model.openFolderPanel() } label: { Label(L.t("添加文件夹", "Add folder"), systemImage: "folder.badge.plus") }
                .help(L.t("添加文件夹 (⇧⌘O)", "Add folder (⇧⌘O)"))
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                Section(L.t("选择检查标准", "Selecting a Check Standard")) {
                    ForEach(model.store.standards) { s in
                        Button { model.selectStandard(s.name) } label: {
                            if s.name == model.currentName { Label(s.menuTitle, systemImage: "checkmark") } else { Text(s.menuTitle) }
                        }
                    }
                    Button { model.selectStandard(nil) } label: {
                        if model.currentName == nil {
                            Label(L.t("不比对，仅查看参数", "No comparison — view info only"), systemImage: "checkmark")
                        } else {
                            Text(L.t("不比对，仅查看参数", "No comparison — view info only"))
                        }
                    }
                }
                Divider()
                Button(L.t("管理标准…", "Manage standards…")) { model.showStandards = true }
            } label: {
                Label(model.currentStandard?.menuTitle ?? L.t("不比对", "No comparison"), systemImage: "checklist")
                    .labelStyle(.titleAndIcon)
            }
            .help(model.currentStandard.map { L.t("检查标准：", "Check standard: ") + $0.menuTitle + "\n" + $0.toolTip } ?? L.t("检查标准", "Check standard"))

            Button { model.exportCSV() } label: { Label(L.t("导出报告", "Export report"), systemImage: "square.and.arrow.up") }
                .help(L.t("导出 CSV 报告", "Export CSV report"))

            Button { lang.zh.toggle() } label: { Text(lang.zh ? "EN" : "中文").frame(minWidth: 34) }
                .help(L.t("切换界面语言", "Switch language"))

            Menu {
                Button(L.t("标准管理", "Standards")) { model.showStandards = true }
                Button(L.t("重新检查全部", "Re-check all")) { model.recheckAll() }
                Button(L.t("清空列表", "Clear list")) { model.clearAll() }
                Divider()
                Button(L.t("检查更新", "Check for updates")) { model.checkUpdate(manual: true) }
                Button(L.t("关于 AceCheck", "About AceCheck")) { model.showAbout = true }
            } label: {
                Label(L.t("设置", "Settings"), systemImage: "gearshape")
            }
        }
    }
}

/// 底部状态栏：统计、进度、更新按钮、版本信息。
@MainActor
struct StatusBar: View {
    @ObservedObject var model = AppModel.shared
    @ObservedObject var lang = Lang.shared

    var body: some View {
        HStack(spacing: 14) {
            if model.items.isEmpty {
                Text(L.t("就绪", "Ready")).foregroundColor(.secondary)
            } else {
                Text(L.t("共 \(model.items.count) 个文件", "\(model.items.count) files"))
                stat(model.count(.pass) + model.count(.advice), L.t("合格", "pass"), Palette.pass)
                stat(model.count(.fail) + model.count(.error), L.t("不合格", "fail"), Palette.fail)
                stat(model.count(.warn), L.t("待确认", "review"), Palette.warn)
            }
            if model.pending > 0 {
                ProgressView(value: Double(model.batchDone), total: Double(max(1, model.batchTotal)))
                    .frame(width: 140)
                Text(L.t("解析中 \(model.batchDone)/\(model.batchTotal)", "Analyzing \(model.batchDone)/\(model.batchTotal)"))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
            }
            if let v = model.cmsNoticeVer {
                Label(L.t("CMS物料允收标准已更新到 ", "CMS standard updated to ") + v, systemImage: "checkmark.circle")
                    .foregroundColor(Palette.pass)
            }
            Spacer()
            if model.updating {
                ProgressView().controlSize(.small)
                Text(L.t("正在下载更新…", "Downloading update…")).foregroundColor(.secondary)
            } else {
                if let u = model.update {
                    Button { model.confirmUpdate(u) } label: {
                        Label(L.t("发现新版本 v\(u.versionText)，点击更新", "New version v\(u.versionText) – click to update"), systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Palette.tip)
                    .controlSize(.small)
                }
                // 常规颜色的「检查更新」，有新版本时也保留，点击手动检查（有新版会弹出升级确认）
                Button { model.checkUpdate(manual: true) } label: {
                    Text(model.checkingUpdate ? L.t("正在检查…", "Checking…") : L.t("检查更新", "Check for updates"))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .disabled(model.checkingUpdate)
                .help(L.t("检查是否有新版本", "Check for a newer version"))
                Text("·").foregroundColor(.secondary)
            }
            Button { model.showAbout = true } label: {
                Text("v\(AppInfo.version)" + (AppInfo.releaseDate.isEmpty ? "" : L.t(" · 发布于 ", " · released ") + AppInfo.releaseDate) +
                     L.t(" · 作者 ", " · by ") + AppInfo.author)
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
        }
        .font(.system(size: 12))
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    func stat(_ n: Int, _ label: String, _ c: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(c).frame(width: 7, height: 7)
            Text("\(n) \(label)")
        }
    }
}
