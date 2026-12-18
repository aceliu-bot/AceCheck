import AppKit
import CryptoKit
import Foundation

/// 在线更新（macOS）：读取 GitHub 仓库的 Release 列表，只看 tag 以 mac-v 开头的正式版（Windows 版用 win-v / v 开头，互不影响），
/// 附件名 AceCheck_mac_v版本.zip → 下载 → 校验 SHA-256（GitHub 提供时）→ 解压 → 退出后替换 AceCheck.app 并重新打开。
struct UpdateInfo {
    var version: [Int]
    var tag: String
    var url: URL
    var assetName: String
    var sha256: String?
    var size: Int64
    var notes: String

    var versionText: String { version.map(String.init).joined(separator: ".") }
}

enum Updater {
    static let tagPrefix = "mac-v"
    static let assetPattern = #"^AceCheck_mac_v[\d.]+\.zip$"#

    static func parseVersion(_ s: String) -> [Int]? {
        let parts = s.split(separator: ".").map { Int($0) }
        if parts.isEmpty || parts.contains(where: { $0 == nil }) { return nil }
        var v = parts.map { $0! }
        while v.count < 3 { v.append(0) }
        return Array(v.prefix(3))
    }

    static func less(_ a: [Int], _ b: [Int]) -> Bool {
        for i in 0..<3 where a[i] != b[i] { return a[i] < b[i] }
        return false
    }

    static var current: [Int] { parseVersion(AppInfo.version) ?? [0, 0, 0] }

    private static func request(_ url: URL) -> URLRequest {
        var r = URLRequest(url: url, timeoutInterval: 30)
        r.setValue("AceCheck-mac-Updater", forHTTPHeaderField: "User-Agent")
        r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        return r
    }

    /// 查询最新 Mac 版；没有新版本返回 nil；网络等错误抛异常。
    static func check() async throws -> UpdateInfo? {
        guard let url = URL(string: "https://api.github.com/repos/\(AppInfo.updateRepo)/releases?per_page=50") else { return nil }
        let (data, resp) = try await URLSession.shared.data(for: request(url))
        if let h = resp as? HTTPURLResponse, h.statusCode != 200 {
            throw AceError("GitHub 返回错误（\(h.statusCode)）", "GitHub returned an error (\(h.statusCode))")
        }
        guard let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return nil }
        let re = try NSRegularExpression(pattern: assetPattern, options: [.caseInsensitive])
        var best: UpdateInfo? = nil
        for rel in list {
            if (rel["draft"] as? Bool) == true || (rel["prerelease"] as? Bool) == true { continue }
            guard let tag = rel["tag_name"] as? String, tag.lowercased().hasPrefix(tagPrefix),
                  let v = parseVersion(String(tag.dropFirst(tagPrefix.count))) else { continue }
            guard less(current, v) else { continue }
            if let b = best, !less(b.version, v) { continue }
            for a in rel["assets"] as? [[String: Any]] ?? [] {
                guard let name = a["name"] as? String,
                      re.firstMatch(in: name, range: NSRange(location: 0, length: (name as NSString).length)) != nil,
                      let s = a["browser_download_url"] as? String, let u = URL(string: s), u.scheme == "https" else { continue }
                let digest = a["digest"] as? String ?? ""
                best = UpdateInfo(version: v, tag: tag, url: u, assetName: name,
                                  sha256: digest.lowercased().hasPrefix("sha256:") ? String(digest.dropFirst(7)).lowercased() : nil,
                                  size: (a["size"] as? NSNumber)?.int64Value ?? 0,
                                  notes: rel["body"] as? String ?? "")
                break
            }
        }
        return best
    }

    /// 下载并解压，返回新的 AceCheck.app 路径。
    static func download(_ u: UpdateInfo) async throws -> URL {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("AceCheck_update", isDirectory: true)
        try? fm.removeItem(at: root)
        let work = root.appendingPathComponent(u.versionText + "_" + String(UUID().uuidString.prefix(8)), isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)

        var req = URLRequest(url: u.url, timeoutInterval: 300)
        req.setValue("AceCheck-mac-Updater", forHTTPHeaderField: "User-Agent")
        let (tmp, resp) = try await URLSession.shared.download(for: req)
        if let h = resp as? HTTPURLResponse, h.statusCode != 200 {
            throw AceError("下载失败（\(h.statusCode)）", "Download failed (\(h.statusCode))")
        }
        let zip = work.appendingPathComponent("package.zip")
        try fm.moveItem(at: tmp, to: zip)

        if let want = u.sha256 {
            let data = try Data(contentsOf: zip)
            let got = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            if got != want {
                throw AceError("下载的文件校验失败（SHA-256 不一致），已取消更新。", "The download failed its SHA-256 check; the update was cancelled.")
            }
        }

        let out = work.appendingPathComponent("pkg", isDirectory: true)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", zip.path, out.path]
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 { throw AceError("解压更新包失败", "Could not extract the update package") }

        guard let app = findApp(in: out) else {
            throw AceError("更新包内容不完整（缺少 AceCheck.app）。", "The update package is incomplete (AceCheck.app missing).")
        }
        if Bundle(url: app)?.bundleIdentifier != AppInfo.bundleID {
            throw AceError("更新包不是 AceCheck。", "The update package is not AceCheck.")
        }
        return app
    }

    private static func findApp(in dir: URL) -> URL? {
        let fm = FileManager.default
        guard let e = fm.enumerator(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return nil }
        for case let u as URL in e where u.pathExtension == "app" {
            if u.lastPathComponent == "AceCheck.app" { return u }
            e.skipDescendants()
        }
        return nil
    }

    /// 当前 App 能否被自动替换（在「下载」等只读的随机路径里运行时不行）。
    static var canReplaceSelf: Bool {
        let app = Bundle.main.bundleURL
        if app.path.contains("/AppTranslocation/") { return false }
        if app.pathExtension != "app" { return false }
        return FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path)
    }

    /// 启动替换脚本：等本程序退出 → 用新版替换 → 重新打开。调用后应立即退出程序。
    static func launchReplacer(newApp: URL) throws {
        let old = Bundle.main.bundleURL.path
        let script = """
        PID="$1"; OLD="$2"; NEW="$3"
        for i in $(seq 1 100); do kill -0 "$PID" 2>/dev/null || break; sleep 0.2; done
        rm -rf "$OLD.old"
        if mv "$OLD" "$OLD.old" && mv "$NEW" "$OLD"; then
          rm -rf "$OLD.old"
        else
          [ -d "$OLD" ] || mv "$OLD.old" "$OLD"
        fi
        xattr -dr com.apple.quarantine "$OLD" 2>/dev/null
        open "$OLD"
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "sh", String(ProcessInfo.processInfo.processIdentifier), old, newApp.path]
        try p.run()
    }
}
