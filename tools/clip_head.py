#!/usr/bin/env python3
"""预滚会不会丢声音：每个片段开头，第一段声音比第一张画面早多少毫秒。预滚从第一张画面起放，比它早的声音会被丢掉。
用法：python3 clip_head.py <放碟的目录>    每个片段读开头几 MB；最后打印分布和最早的 10 个"""
import glob, os, sys

def pts_of(p):
    q = p[4:]
    if q[0] != 0x47 or not q[1] & 0x40 or not q[3] & 0x10: return None
    pid, at = (q[1] & 0x1F) << 8 | q[2], 4 + (1 + q[4] if q[3] & 0x20 else 0)
    if at + 14 > 188 or q[at:at + 3] != b"\0\0\1" or not q[at + 7] & 0x80: return None
    b = q[at + 9:at + 14]
    return pid, (b[0] >> 1 & 7) << 30 | b[1] << 22 | b[2] >> 1 << 15 | b[3] << 7 | b[4] >> 1

rows = []
for path in sorted(glob.glob(sys.argv[1] + "/**/BDMV/STREAM/*.m2ts", recursive=True)):
    if "/BACKUP/" in path: continue
    first, sound = {}, {}
    with open(path, "rb") as f:
        for n in range(6 * 1024 * 1024 // 192):
            p = f.read(192)
            if len(p) < 192: break
            if p[5] & 0x40 and (r := pts_of(p)):
                pid, t = r
                if pid == 0x1011: first.setdefault("v", t)
                elif 0x1100 <= pid < 0x1120: first.setdefault(pid, t)
    if "v" in first and len(first) > 1: rows.append((min(t - first["v"] for k, t in first.items() if k != "v") / 90, path, os.path.getsize(path) / 1e6))
rows.sort()
v = [r[0] for r in rows]
print(f"{len(rows)} 个有声音的片段；声音减画面（毫秒）：最早 {v[0]:.0f}，中位 {v[len(v) // 2]:.0f}，最晚 {v[-1]:.0f}；早过 1 毫秒的 {sum(x < -1 for x in v)} 个，早过 50 的 {sum(x < -50 for x in v)} 个")
for r in rows[:10]: print(f"{r[0]:8.1f} ms  {r[2]:9.1f} MB  {r[1]}")
