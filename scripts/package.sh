#!/bin/sh
# 做发版要传的文件，放在 dist/：安装用的 dmg、第三方库的源码（随包的 GPL、LGPL 库要能从同一个地方拿到源码）、校验和。
# 先跑过 scripts/build-app.sh。用法：sh scripts/package.sh
set -eu
cd "$(dirname "$0")/.."
APP=build/Enban.app
VERSION=$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")
codesign --verify --deep --strict "$APP"

rm -rf dist
mkdir -p dist vendor/sources
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "Enban $VERSION" -srcfolder "$STAGE" -format ULFO "dist/Enban-$VERSION.dmg"

# 地址写在第三方说明里，只在那里维护；SHA-512 用 VLC 源码包 contrib 里登记的
CONTRIB=$(mktemp -d)
trap 'rm -rf "$STAGE" "$CONTRIB"' EXIT
tar -xJf vendor/vlc-*.tar.xz -C "$CONTRIB" --strip-components 3 'vlc-*/contrib/src'
for url in $(grep -oE 'https://[^ |)]+\.tar\.(xz|gz|bz2)' Resources/Licenses/THIRD_PARTY_NOTICES.md | sort -u); do
    name=${url##*/}
    if [ -f "vendor/$name" ]; then cp "vendor/$name" vendor/sources/; continue; fi     # VLC 本身，setup-vlc.sh 核过
    [ -f "vendor/sources/$name" ] || curl -fsSL --connect-timeout 15 --retry 8 --retry-all-errors -o "vendor/sources/$name" "$url"
    sum=$(cat "$CONTRIB"/*/SHA512SUMS | awk -v n="$name" '$2 == n { print $1; exit }')
    [ -n "$sum" ] && echo "$sum  vendor/sources/$name" | shasum -a 512 -c - >/dev/null || { echo "SHA-512 对不上：$name" >&2; exit 1; }
done
tar -cf "dist/Enban-$VERSION-third-party-sources.tar" -C vendor/sources .
(cd dist && shasum -a 256 Enban-* > SHA256SUMS && cat SHA256SUMS)
