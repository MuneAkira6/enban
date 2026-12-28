#!/usr/bin/env python3
"""去隔行的闸门（plugin/deint_gate.c）端到端地查：离屏放一段，把 VLC 交出来的每一张认回原片的第几张。
用法：python3 gate_check.py <VLC.app> <视频文件> [放几秒，默认 12] [-- libVLC 选项…]    要 numpy、ffmpeg，机器别太忙
  VLC.app 里要放好产品的插件。文件从头放；用 ffmpeg -c copy 从碟上切一段出来
原样：两场都和原片一样；去过隔行：有一场和原片一样（yadif 只改另一场）。漏出来：原样显示、而原片那张有梳齿。
"""
import ctypes as C, json, os, subprocess, sys, time, zlib
import numpy as np

args, options = (sys.argv[1:], []) if "--" not in sys.argv else (sys.argv[1:sys.argv.index("--")], sys.argv[sys.argv.index("--") + 1:])
vlc, path, seconds = args[0], args[1], float(args[2]) if len(args) > 2 else 12
sys.argv = ["comb_scan", "/", "/tmp"]            # 只借它的 pair()
from comb_scan import H, W, pair

m = vlc + "/Contents/MacOS"
os.environ["VLC_PLUGIN_PATH"] = m + "/plugins"
C.CDLL(m + "/lib/libvlccore.dylib", C.RTLD_GLOBAL)
L = C.CDLL(m + "/lib/libvlc.dylib")
for f in ("libvlc_new", "libvlc_media_new_path", "libvlc_media_player_new_from_media"): getattr(L, f).restype = C.c_void_p
a = [x.encode() for x in ["--no-audio", "--ignore-config", "--quiet", "--no-osd", "--no-video-title-show", "--deinterlace=1", "--deinterlace-mode=yadif2x", "--no-videotoolbox", "--no-avcodec-corrupted", *options]]
i = C.c_void_p(L.libvlc_new(len(a), (C.c_char_p * len(a))(*a)))
p = C.c_void_p(L.libvlc_media_player_new_from_media(C.c_void_p(L.libvlc_media_new_path(i, path.encode()))))
halves = lambda y: tuple(zlib.crc32(np.ascontiguousarray(y[4 + k:H - 4:2])) for k in (0, 1))        # 最上最下几行 yadif 是抄旁边的，不比
buf, shown = C.create_string_buffer(W * H * 2), []


def lock(_, planes): planes[0], planes[1], planes[2] = (C.addressof(buf) + W * H * k // 4 for k in (0, 4, 5))
def show(*_): shown.append((time.time(), *halves(np.frombuffer(buf, np.uint8, W * H).reshape(H, W))))


keep = C.CFUNCTYPE(None, C.c_void_p, C.POINTER(C.c_void_p))(lock), C.CFUNCTYPE(None, C.c_void_p, C.c_void_p, C.POINTER(C.c_void_p))(lambda *_: None), C.CFUNCTYPE(None, C.c_void_p, C.c_void_p)(show)
L.libvlc_video_set_callbacks(p, *keep, None)
L.libvlc_video_set_format(p, b"I420", W, H, W)
L.libvlc_media_player_play(p)
time.sleep(seconds + 1)
shown = shown[:]

source = subprocess.Popen(["ffmpeg", "-v", "quiet", "-i", path, "-map", "0:v:0", "-t", str(seconds + 10), "-fps_mode", "passthrough", "-vf", "extractplanes=y", "-f", "rawvideo", "-"], stdout=subprocess.PIPE).stdout
top, bottom, comb, last, n = {}, {}, [], None, 0
while len(raw := source.read(W * H)) == W * H:
    y = np.frombuffer(raw, np.uint8).reshape(H, W)
    e, o = halves(y)
    top.setdefault(e, []).append(n); bottom.setdefault(o, []).append(n)      # 静止画面几张一样，挑离上一张最近的
    comb.append(abs(pair(last, y)) if last is not None else 0)
    last, n = y, n + 1
at, rows, used = 0, [], {}
for t, e, o in shown:                            # 静止画面好几张一样：同一张原样只该出一次、去过的出两次，用完了就往后认
    both = sorted(set(top.get(e, [])) & set(bottom.get(o, []))); one = both or sorted(set(top.get(e, [])) | set(bottom.get(o, [])))
    k = next((k for k in one if k >= at and used.get(k, 0) < (1 if both else 2)), one[-1] if one else None)
    if k is not None: at = max(at, k); used[k] = used.get(k, 0) + 1
    rows.append((t, k, "原样" if both else "去过" if one else "对不上"))
seen = [k for _, k, _ in rows if k is not None]
first, end = min(seen, default=0), max(seen, default=0)
raw = [k for _, k, w in rows if w == "原样"]
switches = [(k, w) for (_, k, w), (_, _, was) in zip(rows[1:], rows) if w != was]
print(json.dumps({"文件": os.path.basename(path), "显示": len(rows), "原片": end - first + 1, "原样": len(raw), "去过隔行": sum(w == "去过" for *_, w in rows), "对不上": sum(w == "对不上" for *_, w in rows),
                  "没显示的原片张": [k for k in range(first, end) if k not in set(seen)][:10], "倒退": sum(b < a for a, b in zip(seen, seen[1:])), "原片有梳齿": sum(c >= 3 for c in comb[first:end + 1]),
                  "漏出来": [(k, round(comb[k], 1)) for k in raw if comb[k] >= 3][:20], "开关": switches[:8]}, ensure_ascii=False), flush=True)
os._exit(0)
