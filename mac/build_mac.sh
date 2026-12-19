#!/bin/bash
# AceCheck for Mac 构建脚本（需在 macOS + Xcode 命令行工具上运行；GitHub Actions 的 macOS 构建机会自动调用）
# 用法：bash mac/build_mac.sh [版本号] [发布日期]
# 产物：mac/dist/AceCheck_mac_v版本.zip（内含 AceCheck.app，通用二进制：Apple 芯片 + Intel）
set -euo pipefail
cd "$(dirname "$0")"

VER="${1:-$(tr -d '[:space:]' < VERSION)}"
DATE="${2:-$(date +%Y-%m-%d)}"
echo "==> AceCheck for Mac v$VER ($DATE)"

echo "==> 编译（arm64 + x86_64）"
swift build -c release --arch arm64 --arch x86_64
BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

echo "==> 组装 AceCheck.app"
rm -rf build dist
APP="build/AceCheck.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" dist
cp "$BIN_DIR/AceCheck" "$APP/Contents/MacOS/AceCheck"
sed -e "s/__VERSION__/$VER/g" -e "s/__DATE__/$DATE/g" Info.plist > "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# v1.0.6 起内置精简版 ffmpeg / ffprobe（tools/ffmin 编译，通用二进制）：FFBIN 指向含 ffmpeg、ffprobe 的目录
if [ -n "${FFBIN:-}" ] && [ -x "$FFBIN/ffmpeg" ] && [ -x "$FFBIN/ffprobe" ]; then
  echo "==> 内置 ffmpeg / ffprobe（${FFBIN}）"
  cp "$FFBIN/ffmpeg" "$FFBIN/ffprobe" "$APP/Contents/Resources/"
  chmod 755 "$APP/Contents/Resources/ffmpeg" "$APP/Contents/Resources/ffprobe"
  codesign --force --sign - "$APP/Contents/Resources/ffmpeg" "$APP/Contents/Resources/ffprobe"
  cp docs/ffmpeg-LICENSE.txt "$APP/Contents/Resources/"
  lipo -info "$APP/Contents/Resources/ffprobe"
else
  echo "!! 未提供 FFBIN，本次构建不含 ffmpeg / ffprobe（缩略图不可用，音视频用 AVFoundation 解析）"
fi

echo "==> 生成图标"
ICONSET="build/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -z $d $d Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

echo "==> 临时签名（ad-hoc，Apple 芯片必须）"
codesign --force --deep --sign - "$APP"
codesign --verify --verbose "$APP"
lipo -info "$APP/Contents/MacOS/AceCheck"

echo "==> 打包 zip"
PKG="build/AceCheck_mac_v$VER"
mkdir -p "$PKG"
cp -R "$APP" "$PKG/"
cp docs/README_macOS.txt "docs/使用说明_Mac.txt" docs/ffmpeg-LICENSE.txt "$PKG/"
ditto -c -k --sequesterRsrc --keepParent "$PKG" "dist/AceCheck_mac_v$VER.zip"
ls -l dist
echo "==> 完成：mac/dist/AceCheck_mac_v$VER.zip"
