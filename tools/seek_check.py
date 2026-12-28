#!/usr/bin/env python3
"""检查来回跳转后画面花不花（不开窗口、不出声）。
对每张碟：进最长的标题 → 来回跳 8 次 → 显示出来的每一帧和 ffmpeg 从前面连续解出来的同一段比亮度，差得多的算坏帧。
用法：python3 seek_check.py <VLC.app> <碟>... [-- libVLC 选项...]    要 numpy 和 ffmpeg
"""
import ctypes as C, json, os, struct, subprocess, sys, time
from urllib.parse import quote
import numpy as np
W, H, SPOTS, KEEP = 640, 360, (.2, .6, .3, .7, .5, .1, .8, .4), []

def capture(vlc, disc, options):
    m = f'{vlc}/Contents/MacOS'; os.environ['VLC_PLUGIN_PATH'] = m + '/plugins'
    C.CDLL(m + '/lib/libvlccore.dylib', C.RTLD_GLOBAL); L = C.CDLL(m + '/lib/libvlc.dylib')
    for f in ('libvlc_new', 'libvlc_media_new_location', 'libvlc_media_player_new_from_media'): getattr(L, f).restype = C.c_void_p
    L.libvlc_media_player_get_time.restype = L.libvlc_media_player_get_length.restype = C.c_int64; L.libvlc_media_player_set_time.argtypes = [C.c_void_p, C.c_int64]
    a = [x.encode() for x in ['--no-audio', '--ignore-config', '--no-osd', '--no-video-title-show', '--quiet', '--deinterlace=1', '--deinterlace-mode=yadif2x', *options]]
    i = C.c_void_p(L.libvlc_new(len(a), (C.c_char_p * len(a))(*a)))
    p = C.c_void_p(L.libvlc_media_player_new_from_media(C.c_void_p(L.libvlc_media_new_location(i, ('bluray://' + quote(disc)).encode()))))
    buf = C.create_string_buffer(W * H * 2); frames, stamps, jumps, on = [], [], [], [False]       # I420，三个平面每行都是 W 字节
    def lock(_, pl): pl[0], pl[1], pl[2] = (C.addressof(buf) + W * H * k // 2 for k in (0, 2, 3))
    def show(*_):
        if on[0]: frames.append(np.frombuffer(buf, np.uint8, W * H).reshape(H // 2, 2, W // 2, 2).mean((1, 3), dtype=np.float32)); stamps.append(time.time())
    cb = C.CFUNCTYPE(None, C.c_void_p, C.POINTER(C.c_void_p))(lock), C.CFUNCTYPE(None, C.c_void_p, C.c_void_p, C.POINTER(C.c_void_p))(lambda *_: None), C.CFUNCTYPE(None, C.c_void_p, C.c_void_p)(show)
    L.libvlc_video_set_callbacks(p, *cb, None); L.libvlc_video_set_format(p, b'I420', W, H, W)
    want = max(l for l, *_ in lists(disc)); inside = lambda: abs(L.libvlc_media_player_get_length(p) / 1000 - want) < 2 and L.libvlc_media_player_get_title(p) != 0
    class Title(C.Structure): _fields_ = [('length', C.c_int64), ('name', C.c_char_p), ('flags', C.c_uint)]
    L.libvlc_media_player_play(p); t0 = time.time(); k = 0; time.sleep(3)
    while not inside():                        # 能换标题就换；碟不许就跳过开场，在菜单里按确认，进错了回菜单往右、往下找
        if time.time() - t0 > 150: return None
        n = L.libvlc_media_player_get_length(p)
        if L.libvlc_media_player_get_title(p) == 0:
            for key in ((), (4,), (2,), (4, 4), (2, 2), (4, 2))[k // 6 % 6]: L.libvlc_media_player_navigate(p, key); time.sleep(.5)
            L.libvlc_media_player_navigate(p, 0); k += 1
        else:
            t = C.POINTER(C.POINTER(Title))(); c = L.libvlc_media_player_get_full_title_descriptions(p, C.byref(t))
            if c > 0: L.libvlc_media_player_set_title(p, min(range(c), key=lambda j: abs(t[j][0].length / 1000 - want))); time.sleep(1.5)
            if not inside() and 0 < n < 120_000: L.libvlc_media_player_set_time(p, n - 300)
            elif not inside(): L.libvlc_media_player_set_title(p, 0); k += 5
        time.sleep(2)
    time.sleep(3); on[0] = True
    for x in SPOTS: jumps.append((time.time(), want * x)); L.libvlc_media_player_set_time(p, int(want * x * 1000)); time.sleep(2.5)
    time.sleep(1); on[0] = False; KEEP.extend((buf, cb))       # VLC 还在放，缓冲区不能被回收
    return np.array(frames), np.array(stamps), jumps

def lists(disc):
    """每个播放列表：总长、[(在列表里的开始, 片段, 片段的入点)]，单位秒"""
    out = []
    for name in sorted(os.listdir(f'{disc}/BDMV/PLAYLIST')):
        if not name.endswith('.mpls') or name.startswith('.'): continue
        d = open(f'{disc}/BDMV/PLAYLIST/{name}', 'rb').read(); o = struct.unpack('>I', d[8:12])[0]; n = struct.unpack('>H', d[o + 6:o + 8])[0]; o += 10; at = 0; items = []
        for _ in range(n):
            a, b = struct.unpack('>II', d[o + 14:o + 22]); items.append((at / 45000, f'{disc}/BDMV/STREAM/{d[o + 2:o + 7].decode()}.m2ts', a / 45000)); at += b - a; o += struct.unpack('>H', d[o:o + 2])[0] + 2
        out.append((at / 45000, items))
    return [x for x in out if len({p for _, p, _ in x[1]}) == len(x[1])] or out       # 同一片段反复出现的不是正片

def reference(items, t):
    begin, path, entry = [i for i in items if i[0] <= t][-1]
    info = json.loads(subprocess.check_output(['ffprobe', '-v', 'error', '-select_streams', 'v:0', '-show_entries', 'stream=field_order:format=start_time', '-of', 'json', path]))
    progressive = info['streams'][0].get('field_order') == 'progressive'
    vf = ('' if progressive else 'yadif=1,') + f'extractplanes=y,scale={W // 2}:{H // 2}:flags=area:in_range=full:out_range=full'      # 用 format=gray 会掺进色度
    raw = subprocess.run(['ffmpeg', '-v', 'quiet', '-ss', f"{max(0, entry - float(info['format']['start_time']) + t - begin - 8):.3f}", '-i', path, '-map', '0:v:0', '-t', '14', '-vf', vf, '-f', 'rawvideo', '-'], capture_output=True).stdout
    r = np.frombuffer(raw, np.uint8).reshape(-1, H // 2, W // 2).astype(np.float32); return progressive, r[len(r) // 4:]       # 头几秒 ffmpeg 自己也可能缺参考帧

def one(vlc, disc, options):
    got = capture(vlc, disc, options)
    if got is None: return dict(disc=disc, ok=None, err='进不了正片')
    frames, stamps, jumps = got; items = max(lists(disc), key=lambda x: x[0])[1]; before = None; rows = []
    worst = lambda r, y: np.abs(r - y).reshape(-1, 9, 20, 16, 20).mean((2, 4)).max((1, 2)).min()       # 最像的那帧里，差得最多的 20×20 块
    for k, (at, t) in enumerate(jumps):
        progressive, after = reference(items, t); end = jumps[k + 1][0] if k + 1 < len(jumps) else 1e18
        if not len(after): return dict(disc=disc, ok=None, err='正片文件不完整，取不到标准答案')
        if before is not None:                 # 第一次跳转前的画面没有标准答案，不算
            e = [min(worst(after, y), worst(before, y)) for y, s in zip(frames, stamps) if at <= s < end]; rows.append((len(e), sum(bool(x > 12) for x in e)))
        before = after
    return dict(disc=disc, progressive=progressive, jumps=len(rows), broken_jumps=sum(b > 0 for _, b in rows), frames=sum(n for n, _ in rows), broken=sum(b for _, b in rows), ok=all(b == 0 for _, b in rows))

if __name__ == '__main__':
    args, options = (sys.argv[1:], []) if '--' not in sys.argv else (sys.argv[1:sys.argv.index('--')], sys.argv[sys.argv.index('--') + 1:])
    if args[0] == '--one': print(json.dumps(one(args[1], args[2], options), ensure_ascii=False), flush=True); os._exit(0)
    for disc in args[1:]:
        try: s = subprocess.run([sys.executable, __file__, '--one', args[0], disc, '--', *options], capture_output=True, text=True, timeout=400).stdout.strip().splitlines()
        except subprocess.TimeoutExpired: s = []
        print(s[-1] if s else json.dumps(dict(disc=disc, ok=None, err='超时或崩溃'), ensure_ascii=False), flush=True)
