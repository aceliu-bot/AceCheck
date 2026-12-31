import AppKit
import SwiftUI

/// 右侧详情的外壳：订阅选中项；选中变化后推迟到下一轮主循环再换详情，让表格先画出选中高亮
@MainActor
struct DetailHost: View {
    @ObservedObject var sel = SelectionModel.shared
    @ObservedObject var model = AppModel.shared
    @State private var shown: Set<UUID> = []

    var item: MediaItem? {
        guard shown.count == 1, let id = shown.first else { return nil }
        return model.items.first { $0.id == id }
    }

    var body: some View {
        DetailView(item: item, selectedCount: shown.count)
            .onAppear { shown = sel.ids }
            .onChange(of: sel.ids) { ids in
                DispatchQueue.main.async {
                    // 连续快速点击时只显示最后一次的选中
                    if SelectionModel.shared.ids == ids { shown = ids }
                }
            }
    }
}

/// 右侧详细信息：检查结论、逐条规则结果、全部参数、文件路径。
@MainActor
struct DetailView: View {
    let item: MediaItem?
    var selectedCount = 0
    @ObservedObject var lang = Lang.shared
    @ObservedObject var model = AppModel.shared

    var body: some View {
        Group {
            if let m = item {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header(m)
                        if !m.results.isEmpty { resultsSection(m) }
                        paramsSection(m)
                        if !m.extra.isEmpty { extraSection(m) }
                        pathSection(m)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 34, weight: .light))
                        .foregroundColor(.secondary)
                    Text(selectedCount > 1
                         ? L.t("已选择 \(selectedCount) 个文件", "\(selectedCount) files selected")
                         : L.t("选择一个文件查看详细信息", "Select a file to see its details"))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    func header(_ m: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(m.fileName)
                .font(.system(size: 16, weight: .semibold))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                StatePill(state: m.state)
                Text(m.kind.name + (m.source != nil ? " · " + m.source!.text : ""))
                    .foregroundColor(.secondary)
                    .font(.system(size: 12))
            }
            if !m.issues.isEmpty {
                Text(m.issues)
                    .font(.system(size: 12.5))
                    .foregroundColor(m.state == .fail || m.state == .error ? Palette.fail : .primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    func sectionTitle(_ s: String) -> some View {
        Text(s).font(.system(size: 12, weight: .semibold)).foregroundColor(.secondary).textCase(.uppercase)
    }

    func statusIcon(_ s: Int) -> some View {
        let (name, color): (String, Color) = {
            switch s {
            case 0: return ("checkmark.circle.fill", Palette.pass)
            case 1: return ("xmark.circle.fill", Palette.fail)
            case 3: return ("lightbulb.fill", Palette.tip)
            default: return ("questionmark.circle.fill", Palette.warn)
            }
        }()
        return Image(systemName: name).foregroundColor(color)
    }

    func resultsSection(_ m: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle(L.t("标准比对", "Checks"))
            VStack(spacing: 0) {
                ForEach(m.results) { r in
                    HStack(alignment: .top, spacing: 8) {
                        statusIcon(r.status).frame(width: 16)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.field.name).font(.system(size: 12.5, weight: .medium))
                            Text(L.t("要求 ", "Expected ") + r.expect)
                                .font(.system(size: 11.5)).foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            if !r.note.isEmpty {
                                Text(r.note).font(.system(size: 11.5)).foregroundColor(Palette.warn)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 8)
                        Text(r.actual).font(.system(size: 12.5)).multilineTextAlignment(.trailing)
                            .textSelection(.enabled)
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 10)
                    Divider()
                }
            }
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.2)))
        }
    }

    func paramsSection(_ m: MediaItem) -> some View {
        let fields = Fields.all.filter { $0.applies(to: m.kind) }
        return VStack(alignment: .leading, spacing: 6) {
            sectionTitle(L.t("全部参数", "All parameters"))
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                ForEach(fields) { f in
                    GridRow {
                        Text(f.name).foregroundColor(.secondary)
                        Text(Fields.display(f, m.get(f.key))).textSelection(.enabled)
                    }
                }
            }
            .font(.system(size: 12.5))
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.2)))
        }
    }

    struct ExtraGroup: Identifiable {
        let id: Int
        let title: Tx
        let items: [ExtraItem]
    }

    /// 按出现顺序把扩展信息分组（同组的项是连续添加的）
    static func groups(_ extra: [ExtraItem]) -> [ExtraGroup] {
        var out: [ExtraGroup] = []
        var cur: [ExtraItem] = []
        var title: Tx? = nil
        for x in extra {
            if let t = title, t != x.group {
                out.append(ExtraGroup(id: out.count, title: t, items: cur))
                cur = []
            }
            title = x.group
            cur.append(x)
        }
        if let t = title { out.append(ExtraGroup(id: out.count, title: t, items: cur)) }
        return out
    }

    /// 扩展信息：只展示不比对；需要留意的项下方显示橙色提示
    func extraSection(_ m: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(DetailView.groups(m.extra)) { g in
                VStack(alignment: .leading, spacing: 6) {
                    sectionTitle(g.title.text)
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                        ForEach(g.items) { x in
                            GridRow(alignment: .top) {
                                Text(x.name.text).foregroundColor(.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(x.value.text).textSelection(.enabled)
                                        .fixedSize(horizontal: false, vertical: true)
                                    if let note = x.note {
                                        HStack(alignment: .top, spacing: 4) {
                                            Image(systemName: x.noteInfo ? "info.circle" : "exclamationmark.triangle.fill")
                                            Text(note.text).fixedSize(horizontal: false, vertical: true)
                                        }
                                        .font(.system(size: 11.5))
                                        .foregroundColor(x.noteInfo ? Color.secondary : Palette.warn)
                                    }
                                }
                            }
                        }
                    }
                    .font(.system(size: 12.5))
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.2)))
                }
            }
        }
    }

    func pathSection(_ m: MediaItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle(L.t("文件路径", "Path"))
            Text(m.path).font(.system(size: 12)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(L.t("在访达中显示", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([m.url]) }
                Button(L.t("打开", "Open")) { NSWorkspace.shared.open(m.url) }
                Button(L.t("重新解析", "Re-analyze")) { model.recheck([m.id]) }
            }
            .controlSize(.small)
        }
    }
}
