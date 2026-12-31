import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
        // 启动 5 秒后后台检查更新（不弹窗；有新版本时状态栏「检查更新」旁出现蓝色提醒按钮）
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            AppModel.shared.checkUpdate(manual: false)
        }
        // ⌘V 粘贴添加文件（v1.0.11）。用按键监听而不是 onPasteCommand：后者要求列表有焦点，空列表时不起作用
        pasteMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let mods = e.modifierFlags.intersection([.command, .shift, .option, .control])
            guard mods == .command, e.charactersIgnoringModifiers?.lowercased() == "v" else { return e }
            let handled = MainActor.assumeIsolated { AppDelegate.pasteIntoList() }
            return handled ? nil : e
        }
    }

    private var pasteMonitor: Any?

    /// 只在主窗口处理；弹出窗口（标准管理、关于）和输入框里的 ⌘V 仍是普通的文字粘贴
    static func pasteIntoList() -> Bool {
        guard NSApp.modalWindow == nil, let w = NSApp.keyWindow, !(w is NSPanel),
              w.sheetParent == nil, w.attachedSheet == nil else { return false }
        if let t = w.firstResponder as? NSText, t.isEditable { return false }
        AppModel.shared.pasteFiles()
        return true
    }

    /// 把文件拖到 Dock 图标，或「打开方式 → AceCheck」
    func application(_ application: NSApplication, open urls: [URL]) {
        AppModel.shared.add(urls)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
@MainActor
struct AceCheckApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var lang = Lang.shared
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        WindowGroup {
            MainView()
                .frame(minWidth: 1060, minHeight: 640)
                .id(lang.zh) // 切换语言时整窗重建
        }
        .defaultSize(width: 1280, height: 780)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(L.t("关于 AceCheck", "About AceCheck")) { model.showAbout = true }
                Button(L.t("检查更新…", "Check for Updates…")) { model.checkUpdate(manual: true) }
            }
            CommandGroup(replacing: .newItem) {
                Button(L.t("添加文件…", "Add Files…")) { model.openFilesPanel() }
                    .keyboardShortcut("o", modifiers: .command)
                Button(L.t("添加文件夹…", "Add Folder…")) { model.openFolderPanel() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                // 不设 keyboardShortcut：会和「编辑 → 粘贴」冲突，⌘V 由 AppDelegate 的按键监听处理
                Button(L.t("粘贴文件（⌘V）", "Paste Files (⌘V)")) { model.pasteFiles() }
                    .disabled(model.showStandards || model.showAbout)
                Divider()
                Button(L.t("导出报告…", "Export Report…")) { model.exportCSV() }
                    .keyboardShortcut("e", modifiers: .command)
            }
            CommandMenu(L.t("检查", "Check")) {
                Button(L.t("重新检查全部", "Re-check All")) { model.recheckAll() }
                    .keyboardShortcut("r", modifiers: .command)
                Button(L.t("标准管理…", "Standards…")) { model.showStandards = true }
                    .keyboardShortcut(",", modifiers: [.command, .shift])
                Divider()
                Button(L.t("清空列表", "Clear List")) { model.clearAll() }
                Divider()
                Button(lang.zh ? "Switch to English" : "切换到中文") { lang.zh.toggle() }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
            }
        }
    }
}
