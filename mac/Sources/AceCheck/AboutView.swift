import AppKit
import SwiftUI

@MainActor
struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var lang = Lang.shared

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                LinearGradient(colors: [Color(red: 0.31, green: 0.27, blue: 0.9), Color(red: 0.02, green: 0.71, blue: 0.83)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                HStack(spacing: 16) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("AceCheck").font(.system(size: 26, weight: .bold)).foregroundColor(.white)
                        Text(AppInfo.slogan).font(.system(size: 12.5)).foregroundColor(.white.opacity(0.85))
                    }
                    Spacer()
                }
                .padding(.horizontal, 24)
            }
            .frame(height: 120)

            VStack(alignment: .leading, spacing: 10) {
                row(L.t("版本", "Version"), "v\(AppInfo.version) (macOS)")
                if !AppInfo.releaseDate.isEmpty { row(L.t("发布日期", "Released"), AppInfo.releaseDate) }
                row(L.t("作者", "Author"), AppInfo.author)
                HStack(alignment: .top) {
                    Text(L.t("邮箱", "Email")).foregroundColor(.secondary).frame(width: 80, alignment: .leading)
                    VStack(alignment: .leading, spacing: 4) {
                        Link(AppInfo.email1, destination: URL(string: "mailto:" + AppInfo.email1)!)
                        Link(AppInfo.email2, destination: URL(string: "mailto:" + AppInfo.email2)!)
                    }
                }
                HStack(alignment: .top) {
                    Text(L.t("主页", "Website")).foregroundColor(.secondary).frame(width: 80, alignment: .leading)
                    Link("github.com/" + AppInfo.updateRepo, destination: URL(string: "https://github.com/" + AppInfo.updateRepo)!)
                }
                Text(MediaProbe.ffprobePath != nil
                     ? L.t("音视频解析：ffprobe（\(MediaProbe.ffprobePath!)）", "Media engine: ffprobe (\(MediaProbe.ffprobePath!))")
                     : L.t("音视频解析：macOS AVFoundation（安装 ffmpeg 后自动使用 ffprobe，可解析更多格式）",
                           "Media engine: macOS AVFoundation (install ffmpeg to use ffprobe for more formats)"))
                    .font(.system(size: 11.5))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
            .font(.system(size: 13))
            .padding(24)

            HStack {
                Spacer()
                Button(L.t("关闭", "Close")) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 520)
    }

    func row(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top) {
            Text(k).foregroundColor(.secondary).frame(width: 80, alignment: .leading)
            Text(v).textSelection(.enabled)
        }
    }
}
