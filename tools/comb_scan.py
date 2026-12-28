#!/usr/bin/env python3
"""按隔行编码的片段里，有没有真的梳齿。每个文件撒点只解关键帧，按 16×16 的块判断，把最像的几张存成图给人看。
用法：python3 comb_scan.py <碟的上级目录> <存图的目录> [--points 40]    每个文件一行 JSON，worst 是最像的三处：[单张千分比, 秒, 成对千分比]。要 numpy、Pillow、ffmpeg
  一块像有梳齿：隔一行的二阶差明显大于隔两行的（逐行的画面反过来），并且差得够大。
  只看一张会把拍到的 LED 屏扫描线也算进去，所以像的块再和前一张比（pair）：真隔行时，「这张的上场＋前一张的下场」和「前一张的上场＋这张的下场」
  一个差半场、一个差一场半，梳齿一轻一重；逐行的两边都差一整张，一样重。
"""
import json, os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
import numpy as np
from PIL import Image

W, H = 1920, 1080
root, out = sys.argv[1], sys.argv[2]
points = int(sys.argv[sys.argv.index("--points") + 1]) if "--points" in sys.argv else 40


def blocks(frame):
    f = frame.astype(np.int32)
    c = f[2:-2]
    near = np.abs(f[1:-3] + f[3:-1] - 2 * c)        # 隔一行：两场之间
    far = np.abs(f[:-4] + f[4:] - 2 * c)            # 隔两行：同一场里
    add = lambda x: x[4:1076 - 16].reshape(66, 16, 120, 16).sum((1, 3)) / 256
    n, s = add(near), add(far)
    return (n > 16) & (n > 2 * s)                   # 门槛用造的真隔行和逐行的片子定，见 docs/性能.md


def pair(before, frame):
    """两边一轻一重的块占多少（千分比），正负是哪一场在前。0 上下就是逐行"""
    flagged = blocks(frame)
    p, f = before.astype(np.int32), frame.astype(np.int32)
    rows = np.arange(7, 7 + 1056, 2)                # 下场的行，和 blocks 的块对齐
    a = np.abs(f[rows - 1] + f[rows + 1] - 2 * p[rows]).reshape(66, 8, 120, 16).sum((1, 3))
    b = np.abs(p[rows - 1] + p[rows + 1] - 2 * f[rows]).reshape(66, 8, 120, 16).sum((1, 3))
    return float(((flagged & (b > 1.3 * a)).sum() - (flagged & (a > 1.3 * b)).sum()) / flagged.size * 1000)


def grab(path, at, seconds=1.5):
    raw = subprocess.run(["/usr/sbin/taskpolicy", "-b", "ffmpeg", "-v", "quiet", "-threads", "2", "-skip_frame", "nokey", "-ss", f"{at:.2f}", "-i", path, "-map", "0:v:0", "-t", str(seconds),
                          "-fps_mode", "passthrough", "-pix_fmt", "gray", "-f", "rawvideo", "-"], capture_output=True).stdout
    return np.frombuffer(raw, np.uint8)[:len(raw) // (W * H) * W * H].reshape(-1, H, W)


def confirm(path, at, n=30):
    """像有梳齿的地方，连着解 n 张，成对比较，返回绝对值最大的"""
    raw = subprocess.run(["/usr/sbin/taskpolicy", "-b", "ffmpeg", "-v", "quiet", "-ss", f"{at:.2f}", "-i", path, "-map", "0:v:0", "-frames:v", str(n), "-pix_fmt", "gray", "-f", "rawvideo", "-"], capture_output=True).stdout
    f = np.frombuffer(raw, np.uint8)[:len(raw) // (W * H) * W * H].reshape(-1, H, W)
    return round(max((abs(pair(a, b)) for a, b in zip(f, f[1:])), default=0), 1)


def scan(path):
    j = json.loads(subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=field_order,width,height,r_frame_rate:format=duration", "-of", "json", path], capture_output=True, text=True).stdout or "{}")
    if not j.get("streams"): return None
    v, length = j["streams"][0], float(j.get("format", {}).get("duration", 0))
    if v.get("field_order") in ("progressive", "unknown", None) or v.get("height") != H or v.get("width") != W: return None
    n = min(points, max(1, int(length / 4)))
    best, seen, combed = [], 0, 0
    for k in range(n):
        at = length * (k + .5) / n if n > 1 else 0
        for i, frame in enumerate(grab(path, at)):
            share = float(blocks(frame).mean() * 1000); seen += 1; combed += share > 2
            best.append((share, round(at, 1), i, frame if share > 2 else None)); best = sorted(best, key=lambda x: -x[0])[:3]
    name = os.path.relpath(path, root).replace("/BDMV/STREAM/", "/").replace("/", "__")
    for r, (share, at, i, frame) in enumerate(best):
        if frame is not None: Image.fromarray(frame).save(os.path.join(out, f"{share:06.1f}-{name}-{at}.png"))
    return dict(file=name, seconds=round(length), frames=seen, combed_frames=combed, worst=[(round(s, 1), at, confirm(path, at) if s > 2 else 0) for s, at, *_ in best])


if __name__ == "__main__":
    os.makedirs(out, exist_ok=True)
    files = []
    for folder, _, names in os.walk(root):
        if folder.endswith("/BDMV/STREAM"): files += [os.path.join(folder, n) for n in sorted(names) if n.endswith(".m2ts") and not n.startswith(".")]
    with ThreadPoolExecutor(3) as pool:
        for r in pool.map(scan, files):
            if r: print(json.dumps(r, ensure_ascii=False), flush=True)
