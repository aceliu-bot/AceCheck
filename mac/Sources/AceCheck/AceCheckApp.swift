import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
        // 启动后后台检查更新（不打扰；有新版本时状态栏出现蓝色按钮）
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            AppModel.shared.checkUpdate(manual: false)
        }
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
                .frame(minWidth: 1000, minHeight: 600)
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
