#!/usr/bin/env python3
"""生成一张测试用的碟（BDMV 文件夹），不用真碟就能测打开、颜色、章节、音轨、续播和出错提示。要有 ffmpeg。

流程：警告 8 秒（深灰，不许回菜单）→ 标题 1（10 分钟，4 章，2 条音轨）→ 顶层菜单（深蓝，一直循环，没有按钮）。
正片左起四块：纯红、纯绿、灰 128、肤色 D09070；下面中间的数字是秒数。

用法：python3 make_disc.py <输出文件夹> [--encrypted] [--missing] [--mpeg2]    已有的 m2ts 不重新编码
  --encrypted  做成加密的样子（没有用真的密钥）    --missing  缺正片的 00001.m2ts
  --mpeg2      视频用 MPEG-2，不用 H.264
"""
import os, struct, subprocess, sys

FPS = "24000/1001"
CHAPTERS = [0, 60, 125, 300]          # 秒
LANGUAGES = [b"jpn", b"eng"]
MPEG2 = "--mpeg2" in sys.argv
VIDEO = b"\x02" if MPEG2 else b"\x1b"
U16, U32 = (lambda v: struct.pack(">H", v)), (lambda v: struct.pack(">I", v))


def encode(path, seconds, colors, clock):
    n, args = len(colors), []
    for c in colors:
        args += ["-f", "lavfi", "-i", f"color=c=0x{c}:s={1920 // n}x1080:r={FPS}:d={seconds},format=gbrp"]
    args += ["-f", "lavfi", "-i", f"testsrc=s=480x270:r={FPS}:d={seconds},format=gbrp"]      # 上面有秒数
    for hz in (440, 660):
        args += ["-f", "lavfi", "-i", f"sine=f={hz}:r=48000:d={seconds}"]
    stack = "".join(f"[{i}]" for i in range(n)) + (f"hstack={n}" if n > 1 else "null") + "[bg];"
    stack += f"[bg][{n}]overlay=x=720:y=810," if clock else f"[{n}]nullsink;[bg]"
    video = stack + ("scale=out_color_matrix=bt709:out_range=tv,format=yuv420p,"
                     "setparams=range=tv:color_primaries=bt709:color_trc=bt709:colorspace=bt709[v]")
    subprocess.run(["ffmpeg", "-v", "error", "-y", *args, "-filter_complex", video,
                    "-map", "[v]", "-map", f"{n + 1}:a", "-map", f"{n + 2}:a", "-t", str(seconds),
                    *(["-c:v", "mpeg2video", "-q:v", "3", "-bf", "2", "-g", "24"] if MPEG2 else
                      ["-c:v", "libx264", "-preset", "veryfast", "-qp", "4", "-bf", "2",
                       "-x264-params", "aud=1:keyint=24:min-keyint=24:scenecut=0:open-gop=0"]),
                    "-c:a", "ac3", "-ac", "2", "-b:a", "192k", "-metadata:s:a:0", "language=jpn", "-metadata:s:a:1", "language=eng",
                    # 垫到 4 Mbps：码率太低时 VLC 一次读过好几秒，标题号和时间会比画面早
                    "-muxrate", "20M" if MPEG2 else "4M", "-f", "mpegts", "-mpegts_m2ts_mode", "1", path], check=True)


def scan(path):
    """走一遍 192 字节的包：关键帧的 (PTS, 包号)、最后的 PTS、PCR 的 PID、总包数。"""
    keys, last, pcr_pid, spn = [], 0, 0x1001, 0
    with open(path, "rb") as f:
        while (p := f.read(192)) and len(p) == 192:
            t = p[4:]
            pid, start, field = (t[1] & 0x1F) << 8 | t[2], t[1] & 0x40, t[3] >> 4 & 3
            skip = 4 + (t[4] + 1 if field & 2 else 0)
            if field & 2 and t[4] and t[5] & 0x10:
                pcr_pid = pid
            if pid == 0x1011 and start and field & 1 and t[skip + 7] & 0x80:
                b = t[skip + 9:skip + 14]
                pts = (b[0] >> 1 & 7) << 30 | b[1] << 22 | b[2] >> 1 << 15 | b[3] << 7 | b[4] >> 1
                last = max(last, pts)
                if field & 2 and t[4] and t[5] & 0x40:
                    keys.append((pts, spn))
            spn += 1
    return keys, last, pcr_pid, spn


def clpi(keys, last, pcr_pid, packets):
    start, end = keys[0][0] // 2, (last + 3754) // 2
    info = bytes([0, 0, 1, 1]) + U32(0) + U32(6_000_000) + U32(packets) + bytes(128) + U16(30) + b"\x80HDMV" + bytes(25) + bytes(16)
    seq = bytes([0, 1]) + U32(0) + bytes([1, 0]) + U16(pcr_pid) + U32(0) + U32(start) + U32(end)
    isrc = b"0" * 12 + bytes(4)
    streams = U16(0x1011) + b"\x15" + VIDEO + b"\x61\x30\0\0" + isrc
    for i, lang in enumerate(LANGUAGES):
        streams += U16(0x1100 + i) + b"\x15\x81\x31" + lang + isrc
    prog = bytes([0, 1]) + U32(0) + U16(0x100) + bytes([1 + len(LANGUAGES), 0]) + streams
    coarse, fine, previous = b"", b"", None
    for i, (pts, spn) in enumerate(keys):
        key = (pts >> 19, spn >> 17)
        if key != previous:
            coarse += U32(i << 14 | pts >> 19 & 0x3FFF) + U32(spn)
            previous = key
        fine += U32(1 << 28 | (pts >> 9 & 0x7FF) << 17 | spn & 0x1FFFF)
    counts = (1 << 34 | len(coarse) // 8 << 18 | len(fine) // 4).to_bytes(6, "big")
    ep = bytes([0, 1]) + U16(0x1011) + counts + U32(14) + U32(4 + len(coarse)) + coarse + fine
    body, offsets = b"", []
    for part in (seq, prog, U16(1) + ep):
        offsets.append(40 + 4 + len(info) + len(body))
        body += U32(len(part)) + part
    offsets.append(40 + 4 + len(info) + len(body))
    return b"HDMV0200" + b"".join(map(U32, offsets)) + bytes(16) + U32(len(info)) + info + body + U32(0), start, end


def mpls(clip, start, end, chapters, uo=bytes(8)):
    streams = b"\x09\x01" + U16(0x1011) + bytes(6) + b"\x05" + VIDEO + b"\x61\0\0\0"
    for i, lang in enumerate(LANGUAGES):
        streams += b"\x09\x01" + U16(0x1100 + i) + bytes(6) + b"\x05\x81\x31" + lang
    stn = bytes([0, 0, 1, len(LANGUAGES)]) + bytes(6) + bytes(4) + streams
    item = b"%05dM2TS" % clip + bytes([0, 1, 0]) + U32(start) + U32(end) + uo + bytes(4) + U16(len(stn)) + stn
    playlist = bytes(2) + U16(1) + U16(0) + U16(len(item)) + item
    marks = U16(len(chapters)) + b"".join(b"\0\1\0\0" + U32(start + int(c * 45000)) + b"\xff\xff" + bytes(4) for c in chapters)
    app = bytes([0, 1, 0, 0]) + uo + b"\x40\0"
    pos = 40 + 4 + len(app)
    return (b"MPLS0200" + U32(pos) + U32(pos + 4 + len(playlist)) + bytes(24)
            + U32(len(app)) + app + U32(len(playlist)) + playlist + U32(len(marks)) + marks)


def main():
    out, flags = sys.argv[1], sys.argv[2:]
    bdmv = os.path.join(out, "BDMV")
    for d in ("CLIPINF", "PLAYLIST", "STREAM", "META/DL"):
        os.makedirs(os.path.join(bdmv, d), exist_ok=True)

    def write(name, data):
        with open(os.path.join(bdmv, name), "wb") as f:
            f.write(data)

    clips = [(8, ["202020"], False, [0], b"\xc0" + bytes(7)),       # 不许回菜单、不许换标题
             (600, ["FF0000", "00FF00", "808080", "D09070"], True, CHAPTERS, bytes(8)),
             (8, ["203060"], False, [0], bytes(8))]
    for i, (seconds, colors, clock, chapters, uo) in enumerate(clips):
        stream = os.path.join(bdmv, f"STREAM/{i:05}.m2ts")
        if not os.path.exists(stream):
            encode(stream, seconds, colors, clock)
        data, start, end = clpi(*scan(stream))
        write(f"CLIPINF/{i:05}.clpi", data)
        write(f"PLAYLIST/{i:05}.mpls", mpls(i, start, end, chapters, uo))
    if "--encrypted" in flags:                                                 # 样子和真加密一样：标志设上，每 6144 字节只有前 16 是明文
        os.makedirs(os.path.join(out, "AACS"), exist_ok=True)
        with open(os.path.join(out, "AACS/Unit_Key_RO.inf"), "wb") as f:
            f.write(bytes(2048))
        scramble = bytes(b ^ 0xA5 for b in range(256))
        for i in range(len(clips)):
            path = os.path.join(bdmv, f"STREAM/{i:05}.m2ts")
            with open(path, "rb") as f:
                data = f.read()
            units = (data[k:k + 6144] for k in range(0, len(data), 6144))
            write(f"STREAM/{i:05}.m2ts", b"".join(bytes([u[0] | 0xC0]) + u[1:16] + u[16:].translate(scramble) for u in units))
    if "--missing" in flags:
        os.remove(os.path.join(bdmv, "STREAM/00001.m2ts"))

    play, jump_title, jump_object = b"\x22\x80\0\0", b"\x21\x81\0\0", b"\x21\x80\0\0"
    objects = [(0x6000, [(play, 0), (jump_title, 1)]), (0, [(play, 2), (jump_object, 1)]), (0, [(play, 1), (jump_title, 0)])]
    movie = U32(0) + U16(len(objects)) + b"".join(
        U16(flag) + U16(len(cmds)) + b"".join(op + U32(dst) + U32(0) for op, dst in cmds) for flag, cmds in objects)
    write("MovieObject.bdmv", b"MOBJ0200" + bytes(32) + U32(len(movie)) + movie)
    hdmv = lambda kind, ref: b"\x40\0\0\0" + U16(kind) + U16(ref) + U32(0)
    index = hdmv(0, 0) + hdmv(0x4000, 1) + U16(1) + hdmv(0, 2)
    write("index.bdmv", b"INDX0200" + U32(78) + bytes(28) + U32(34) + bytes(34) + U32(len(index)) + index)
    write("META/DL/bdmt_eng.xml", b'<?xml version="1.0" encoding="utf-8"?>\n<disclib xmlns="urn:BDA:bdmv;disclib">'
          b'<di:discinfo xmlns:di="urn:BDA:bdmv;discinfo"><di:title><di:name>Enban Test Disc</di:name></di:title>'
          b'<di:language>eng</di:language></di:discinfo></disclib>\n')


main()
