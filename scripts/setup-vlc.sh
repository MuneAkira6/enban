#!/bin/sh
# 下载 VideoLAN 官方 dmg，核对 SHA-256，把 libVLC、头文件和要带的插件取到 vendor/vlc/，再编译自己的插件 plugin/*.c。
# 用法：sh scripts/setup-vlc.sh [已有的 dmg]
# 升级 VLC：改 VERSION 和两个 SHA256（官方同目录的 .sha256），重跑，再把 docs/SPEC.md 的验收重做一遍；
#   Resources/Licenses/THIRD_PARTY_NOTICES.md 的版本照源码包 contrib/src/*/rules.mak 改。
set -eu
cd "$(dirname "$0")/.."
VERSION=3.0.24
SHA256=64a89d93cdd30b0e97131743e246373db82d6826ea882d265d46d74b136da2b7
SOURCE_SHA256=e7cab503d1d7d5849b89d2cf0e1ee60d0ef6d012407791b644b9cfc0cc225fdf     # 源码包，只用里面的插件头文件
# packetizer_mpegvideo、packetizer_vc1 少了，MPEG-2 和 VC-1 的碟只有声音。
# 除 deinterlace（含 GPL 的 yadif）外都是 LGPL；vout_macosx 不能删，caopengllayer 的选项在它那里注册
PLUGINS="libbluray ts packetizer_h264 packetizer_mpegvideo packetizer_vc1 packetizer_a52 packetizer_dts packetizer_mlp packetizer_copy avcodec videotoolbox
lpcm caopengllayer vout_macosx glconv_cvpx cvpx chain swscale yuvp blend auhal audio_format float_mixer integer_mixer
simple_channel_mixer trivial_channel_mixer speex_resampler scaletempo deinterlace"

mkdir -p vendor
DMG=${1:-vendor/vlc-$VERSION-arm64.dmg}
[ -f "$DMG" ] || curl -fL --connect-timeout 15 --retry 8 --retry-all-errors -o "$DMG" "https://download.videolan.org/pub/videolan/vlc/$VERSION/macosx/vlc-$VERSION-arm64.dmg"
echo "$SHA256  $DMG" | shasum -a 256 -c - >/dev/null || { echo "SHA-256 对不上：$DMG" >&2; exit 1; }
SOURCE=vendor/vlc-$VERSION.tar.xz
[ -f "$SOURCE" ] || curl -fL --connect-timeout 15 --retry 8 --retry-all-errors -o "$SOURCE" "https://download.videolan.org/pub/videolan/vlc/$VERSION/vlc-$VERSION.tar.xz"
echo "$SOURCE_SHA256  $SOURCE" | shasum -a 256 -c - >/dev/null || { echo "SHA-256 对不上：$SOURCE" >&2; exit 1; }

MNT=$(mktemp -d)
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$MNT" "$DMG"
trap 'hdiutil detach -quiet "$MNT"; rmdir "$MNT"' EXIT
SRC="$MNT/VLC.app/Contents/MacOS"
rm -rf vendor/vlc
mkdir -p vendor/vlc/lib vendor/vlc/plugins
# -X：不带隔离标记（内容已经用 SHA-256 核过）
cp -RX "$SRC/include" vendor/vlc/include
cp -PX "$SRC"/lib/*.dylib vendor/vlc/lib/
for p in $PLUGINS; do cp -X "$SRC/plugins/lib${p}_plugin.dylib" vendor/vlc/plugins/; done
mkdir vendor/vlc/plugin-include
tar -xJf "$SOURCE" -C vendor/vlc/plugin-include --strip-components 2 "vlc-$VERSION/include"
for c in plugin/*.c; do
    clang -std=gnu11 -O2 -Wall -Wextra -Wno-unused-parameter -arch arm64 -mmacosx-version-min=14.0 -bundle -D__PLUGIN__ \
        -Ivendor/vlc/plugin-include "$c" -o "vendor/vlc/plugins/libenban_$(basename "$c" .c)_plugin.dylib" -Lvendor/vlc/lib -lvlccore
done
# 插件清单的缓存。没有它，新拷的 app 第一次启动要逐个加载插件，很慢；里面存的是相对路径，可以跟着插件一起拷走
VLC_PLUGIN_PATH="$PWD/vendor/vlc/plugins" /usr/bin/python3 - vendor/vlc/lib <<'PY'
import ctypes, sys
ctypes.CDLL(sys.argv[1] + "/libvlccore.dylib", ctypes.RTLD_GLOBAL)
vlc = ctypes.CDLL(sys.argv[1] + "/libvlc.dylib")
vlc.libvlc_new.restype = ctypes.c_void_p
args = [b"--reset-plugins-cache", b"--ignore-config", b"--quiet"]
if not vlc.libvlc_new(len(args), (ctypes.c_char_p * len(args))(*args)):
    sys.exit("libvlc_new 失败")
PY
[ -s vendor/vlc/plugins/plugins.dat ] || { echo "没有生成 plugins.dat" >&2; exit 1; }
echo "vendor/vlc：VLC ${VERSION}，插件 $(ls vendor/vlc/plugins/*.dylib | wc -l | tr -d ' ') 个，$(du -sh vendor/vlc | cut -f1)"
