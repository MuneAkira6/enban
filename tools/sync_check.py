#!/usr/bin/env python3
"""跳转后音画对不对得上（不开窗口、不出声）。做一张每秒闪白 0.1 秒、同时响一声的碟，来回跳，比较闪白显示和响声该放的时刻。
用法：python3 sync_check.py <VLC.app> <放碟的临时目录> [-- libVLC 选项...]    输出每次跳转后的差（毫秒，正数是声音晚）和声音断没断
"""
import ctypes as C, os, statistics as S, subprocess, sys, time
from urllib.parse import quote
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
args, options = (sys.argv[1:], []) if "--" not in sys.argv else (sys.argv[1:sys.argv.index("--")], sys.argv[sys.argv.index("--") + 1:])
vlc, disc = args[0], os.path.join(args[1], "sync")
if not os.path.exists(disc):
    G = {"__name__": "make_disc"}
    exec(compile(open(HERE + "/../Tests/make_disc.py").read().rsplit("main()", 1)[0], "make_disc", "exec"), G)

    def encode(path, seconds, colors, clock):
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", f"color=c=black:s=1920x1080:r=24000/1001:d={seconds}", "-f", "lavfi", "-i", f"sine=f=1000:r=48000:d={seconds}",
                        "-filter_complex", "[0:v]drawbox=c=white:t=fill:enable='lt(mod(t,1),0.1)',format=yuv420p[v];[1:a]volume='if(lt(mod(t,1),0.1),1,0)':eval=frame,asplit[a][b]", "-map", "[v]", "-map", "[a]", "-map", "[b]", "-t", str(seconds),
                        *G["TAIL"], path], check=True)
    source = open(HERE + "/../Tests/make_disc.py").read()
    tail = source[source.index('"-t", str(seconds),') + len('"-t", str(seconds),'):]
    G["TAIL"] = eval("[" + tail[:tail.index("path]")] + "]", G)
    G["encode"] = encode
    sys.argv = ["make_disc.py", disc]
    G["main"]()

m = f"{vlc}/Contents/MacOS"
os.environ["VLC_PLUGIN_PATH"] = m + "/plugins"
core = C.CDLL(m + "/lib/libvlccore.dylib", C.RTLD_GLOBAL)
core.mdate.restype = C.c_int64
L = C.CDLL(m + "/lib/libvlc.dylib")
for f in ("libvlc_new", "libvlc_media_new_location", "libvlc_media_player_new_from_media"): getattr(L, f).restype = C.c_void_p
L.libvlc_media_player_set_time.argtypes = [C.c_void_p, C.c_int64]
a = [x.encode() for x in ["--ignore-config", "--quiet", "--no-osd", "--deinterlace=1", "--deinterlace-mode=yadif2x", "--audio-resampler=speex", *options]]
i = C.c_void_p(L.libvlc_new(len(a), (C.c_char_p * len(a))(*a)))
p = C.c_void_p(L.libvlc_media_player_new_from_media(C.c_void_p(L.libvlc_media_new_location(i, ("bluray://" + quote(disc)).encode()))))
W, H = 320, 180
buf = C.create_string_buffer(W * H * 2)
video, audio = [], []
P = C.POINTER(C.c_void_p)


def lock(_, planes): planes[0], planes[1], planes[2] = (C.addressof(buf) + W * H * k // 4 for k in (0, 4, 5))
def show(*_): video.append((core.mdate(), buf.raw[W * 90 + 160] > 128))
def play(_, data, count, pts):
    x = np.abs(np.frombuffer((C.c_char * (count * 4)).from_address(data), np.int16)[::2].astype(int))
    audio.append((pts, count, [pts + int(k) * 1000000 // 48000 for k in np.where(x > 2000)[0][:1]]))


keep = (C.CFUNCTYPE(None, C.c_void_p, P)(lock), C.CFUNCTYPE(None, C.c_void_p, C.c_void_p, P)(lambda *_: None), C.CFUNCTYPE(None, C.c_void_p, C.c_void_p)(show), C.CFUNCTYPE(None, C.c_void_p, C.c_void_p, C.c_uint, C.c_int64)(play))
L.libvlc_video_set_callbacks(p, *keep[:3], None)
L.libvlc_video_set_format(p, b"I420", W, H, W)
L.libvlc_audio_set_callbacks(p, keep[3], None, None, None, None, None)
L.libvlc_audio_set_format(p, b"S16N", 48000, 2)
L.libvlc_media_player_play(p)
time.sleep(14)                                          # 过了 8 秒的警告，进正片
marks = [("一直放", core.mdate())]
for t in (100, 400, 50.5, 300.3, 200.7, 500.2):
    time.sleep(6)
    marks.append((f"跳到 {t}", core.mdate()))
    L.libvlc_media_player_set_time(p, int(t * 1000))
time.sleep(6)
marks.append(("", core.mdate()))
for (name, begin), (_, end) in zip(marks, marks[1:]):
    begin += 300000 if name != "一直放" else 0             # 旧位置的尾巴不算
    v = [t for (t, on), (_, was) in zip(video[1:], video) if on and not was and begin < t < end]
    s = [b[0] for (_, _, b), (_, _, was) in zip(audio[1:], audio) if b and not was and begin < b[0] < end]
    gaps = [(b[0] - x[0] - x[1] * 1000000 // 48000) / 1000 for x, b in zip(audio, audio[1:]) if begin < x[0] < end and begin < b[0] < end]
    d = [min((x - t for x in s), key=abs) / 1000 for t in v if s]
    print(f"{name:10} 闪 {len(v)} 次 响 {len(s)} 次，差 {[round(x) for x in d]} 中位 {round(S.median(d)) if d else None}；声音最大空隙 {round(max(map(abs, gaps), default=0), 1)} 毫秒", flush=True)
os._exit(0)
