#!/bin/sh
# 编出 build/Enban.app：Swift 外壳＋libVLC＋插件，ad-hoc 签名。先跑过 scripts/setup-vlc.sh。
# 用法：sh scripts/build-app.sh
set -eu
cd "$(dirname "$0")/.."
VERSION=0.2.0
BUILD=$((63 + $(git rev-list --count HEAD)))     # 公开前的历史有 63 个提交，接着数
[ -s vendor/vlc/plugins/plugins.dat ] || { echo "先跑 sh scripts/setup-vlc.sh" >&2; exit 1; }
swift build -c release -q
BIN=$(swift build -c release --show-bin-path)

APP=build/Enban.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks" "$APP/Contents/Resources/vlc"
cp "$BIN/Enban" "$APP/Contents/MacOS/Enban"
cp -P vendor/vlc/lib/*.dylib "$APP/Contents/Frameworks/"
cp -R vendor/vlc/plugins "$APP/Contents/Resources/vlc/plugins"   # plugins.dat 放 Frameworks 里签名会不通过
cp -R Resources/. "$APP/Contents/Resources/"
swift scripts/make-icon.swift "$APP/Contents/Resources/AppIcon.icns"
cp LICENSE "$APP/Contents/Resources/Licenses/GPL-3.0.txt"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>io.github.muneakira6.enban</string>
  <key>CFBundleName</key><string>Enban</string>
  <key>CFBundleExecutable</key><string>Enban</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>ja</string><string>zh-Hans</string></array>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.video</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>GPL-3.0-or-later</string>
  <key>CFBundleDocumentTypes</key><array><dict>
    <key>CFBundleTypeName</key><string>BDMV folder</string>
    <key>CFBundleTypeRole</key><string>Viewer</string>
    <key>LSHandlerRank</key><string>Alternate</string>
    <key>LSItemContentTypes</key><array><string>public.folder</string></array>
  </dict></array>
</dict></plist>
PLIST
plutil -lint -s "$APP/Contents/Info.plist"

# 所有二进制只能引用系统的库和 app 自己里面的
BAD=$(find "$APP" -type f \( -name '*.dylib' -o -path '*/MacOS/*' \) -exec otool -L {} + | grep '^	' | grep -vE '^	(/usr/lib/|/System/Library/|@rpath/libvlc|\.libs/lib)' || true)
[ -z "$BAD" ] || { echo "引用了包外的库：" >&2; echo "$BAD" >&2; exit 1; }

# 只签外层，VLC 的库保留 VideoLAN 的签名。不开 Hardened Runtime：签名方不同，开了会起不来
codesign -f -s - "$APP" 2>/dev/null
codesign --verify --deep --strict "$APP"
echo "$APP  $VERSION ($(git rev-parse --short HEAD)$(git diff --quiet HEAD -- Sources Resources scripts || echo '+dirty'))  $(du -sh "$APP" | cut -f1)"
