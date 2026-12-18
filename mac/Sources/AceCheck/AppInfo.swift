import Foundation
import SwiftUI

/// 版本、作者等信息。版本号与发布日期由打包脚本写入 Info.plist（与 GitHub Release 的 tag mac-v版本 一致）。
enum AppInfo {
    static let name = "AceCheck"
    static let updateRepo = "aceliu-bot/AceCheck"
    static let author = "Ace"
    static let email1 = "shuang.liu@transsion.com"
    static let email2 = "Duals@163.com"
    static let bundleID = "com.ace.acecheck"
    static let homepage = "https://aceliu-bot.github.io/AceCheck/"

    static var version: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0.0"
    }

    static var releaseDate: String {
        (Bundle.main.object(forInfoDictionaryKey: "AceReleaseDate") as? String) ?? ""
    }

    static var slogan: String {
        L.t("图片 · 音频 · 视频 · 字幕  物料参数检查与标准比对", "Media spec checker for images, audio, video & subtitles")
    }
}

/// 界面语言：首次运行默认英文，切换后记住选择（UserDefaults: lang = en / zh）。
final class Lang: ObservableObject {
    static let shared = Lang()

    @Published var zh: Bool {
        didSet { UserDefaults.standard.set(zh ? "zh" : "en", forKey: "lang") }
    }

    private init() {
        zh = UserDefaults.standard.string(forKey: "lang") == "zh"
    }
}

enum L {
    static var zh: Bool { Lang.shared.zh }
    static func t(_ zh: String, _ en: String) -> String { Lang.shared.zh ? zh : en }
}

/// 同时保存中英文的文字，显示时按当前语言取。
struct Tx: Equatable {
    let zh: String
    let en: String
    init(_ zh: String, _ en: String) { self.zh = zh; self.en = en }
    static func same(_ s: String) -> Tx { Tx(s, s) }
    var text: String { L.t(zh, en) }
}

/// 带中英文说明的错误。
struct AceError: LocalizedError {
    let tx: Tx
    init(_ zh: String, _ en: String) { tx = Tx(zh, en) }
    var errorDescription: String? { tx.text }
}

func errText(_ error: Error) -> String {
    if let a = error as? AceError { return a.tx.text }
    return error.localizedDescription
}

func errTx(_ error: Error) -> Tx {
    if let a = error as? AceError { return a.tx }
    let s = error.localizedDescription
    return Tx(s, s)
}

/// 配色（与 Windows 版一致）。
enum Palette {
    static let bar = Color(red: 30 / 255, green: 27 / 255, blue: 75 / 255)
    static let primary = Color(red: 79 / 255, green: 70 / 255, blue: 229 / 255)
    static let accent = Color(red: 1, green: 200 / 255, blue: 61 / 255)
    static let pass = Color(red: 21 / 255, green: 128 / 255, blue: 61 / 255)
    static let passBg = Color(red: 220 / 255, green: 252 / 255, blue: 231 / 255)
    static let fail = Color(red: 185 / 255, green: 28 / 255, blue: 28 / 255)
    static let failBg = Color(red: 254 / 255, green: 226 / 255, blue: 226 / 255)
    static let warn = Color(red: 180 / 255, green: 83 / 255, blue: 9 / 255)
    static let warnBg = Color(red: 254 / 255, green: 243 / 255, blue: 199 / 255)
    static let tip = Color(red: 29 / 255, green: 78 / 255, blue: 216 / 255)
    static let tipBg = Color(red: 219 / 255, green: 234 / 255, blue: 254 / 255)
    static let grayFg = Color(red: 91 / 255, green: 100 / 255, blue: 116 / 255)
    static let grayBg = Color(red: 236 / 255, green: 238 / 255, blue: 242 / 255)
}
