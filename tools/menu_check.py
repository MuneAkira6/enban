#!/usr/bin/env python3
"""逐张检查 BDMV 文件夹的菜单在 libVLC 里能不能用（不开窗口、不出声）。
对每张碟：等开始播放 → 切到 title 0（顶层菜单）→ 存一帧 → 右、下、确认 → 看 title／章节／时间有没有跳。
用法：python3 menu_check.py <VLC.app> <碟的上级目录> <输出目录> [并行数]
"""
import ctypes as C, json, os, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor
W, H = 960, 540

def one(vlc, disc, out):
    m = f'{vlc}/Contents/MacOS'; os.environ['VLC_PLUGIN_PATH'] = m + '/plugins'
    C.CDLL(m + '/lib/libvlccore.dylib', C.RTLD_GLOBAL); L = C.CDLL(m + '/lib/libvlc.dylib')
    for f in ('libvlc_new', 'libvlc_media_new_path', 'libvlc_media_new_location', 'libvlc_media_player_new_from_media'): getattr(L, f).restype = C.c_void_p
    L.libvlc_media_player_get_time.restype = C.c_int64
    a = [b'--no-audio', b'--ignore-config', b'--no-osd', b'--no-video-title-show', b'--quiet']
    i = C.c_void_p(L.libvlc_new(len(a), (C.c_char_p * len(a))(*a)))
    from urllib.parse import quote
    p = C.c_void_p(L.libvlc_media_player_new_from_media(C.c_void_p(L.libvlc_media_new_location(i, ('bluray://' + quote(disc)).encode()))))
    buf = C.create_string_buffer(W * H * 4)
    LOCK = C.CFUNCTYPE(C.c_void_p, C.c_void_p, C.POINTER(C.c_void_p)); UN = C.CFUNCTYPE(None, C.c_void_p, C.c_void_p, C.POINTER(C.c_void_p)); DI = C.CFUNCTYPE(None, C.c_void_p, C.c_void_p)
    def lock(_, pl): pl[0] = C.addressof(buf); return None
    cb = LOCK(lock), UN(lambda *_: None), DI(lambda *_: None)
    L.libvlc_video_set_callbacks(p, *cb, None); L.libvlc_video_set_format(p, b'RV32', W, H, W * 4)
    st = lambda: dict(title=L.libvlc_media_player_get_title(p), ch=L.libvlc_media_player_get_chapter(p), chs=L.libvlc_media_player_get_chapter_count(p), t=L.libvlc_media_player_get_time(p) // 1000)
    def save(n): subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'bgr0', '-s', f'{W}x{H}', '-i', '-', '-frames:v', '1', f'{out}/{n}.png'], input=buf.raw)
    name = '_'.join(disc.split('/')[-3:]).replace(' ', ''); r = dict(disc=disc); t0 = time.time(); L.libvlc_media_player_play(p)
    while L.libvlc_media_player_get_state(p) != 3 and time.time() - t0 < 30: time.sleep(.3)
    time.sleep(4); r['first'] = st()
    for k in range(12):                       # 警告画面期间碟会禁止回菜单，隔 5 秒再试
        L.libvlc_media_player_set_title(p, 0); time.sleep(5); s = st()
        if s['title'] == 0: break
    r['menu'] = s; r['menu_wait'] = round(time.time() - t0); time.sleep(14); save(name + '_1')
    for n in (4, 2): L.libvlc_media_player_navigate(p, n); time.sleep(.6)
    time.sleep(1); save(name + '_2'); L.libvlc_media_player_navigate(p, 0); time.sleep(8); r['after'] = st(); save(name + '_3')
    r['ok'] = r['menu']['title'] == 0 and r['after']['title'] != 0
    print(json.dumps(r, ensure_ascii=False), flush=True); os._exit(0)

if __name__ == '__main__':
    if sys.argv[1] == '--one': one(*sys.argv[2:5])
    vlc, root, out = sys.argv[1:4]; n = int(sys.argv[4]) if len(sys.argv) > 4 else 3; os.makedirs(out, exist_ok=True); L = []
    for r, d, f in os.walk(root):
        if 'BDMV' in d and os.path.exists(r + '/BDMV/index.bdmv'): L.append(r); d[:] = []
    def go(x):
        try: s = subprocess.run([sys.executable, __file__, '--one', vlc, x, out], capture_output=True, text=True, timeout=200).stdout.strip().splitlines()
        except subprocess.TimeoutExpired: s = []
        l = s[-1] if s else json.dumps(dict(disc=x, ok=False, err='超时或崩溃'), ensure_ascii=False)
        print(l, flush=True); return json.loads(l)
    with ThreadPoolExecutor(n) as e: R = list(e.map(go, sorted(L)))
    print(f"# {sum(x['ok'] for x in R)}/{len(R)} 张菜单可用")
