#!/usr/bin/env python3
"""验收（docs/SPEC.md 的 V1〜V13）里能自动跑的。静音，在后台开 app，截窗口取像素；会用真鼠标的在函数说明里写了「占屏幕」。

用法：python3 Tests/accept.py <项> [参数…]    先 sh scripts/build-app.sh
每次都拷一份 app、换个标识来跑：设置和平时用的分开，跑到一半重新编译、同时跑几项都不影响。
"""
import atexit, hashlib, json, os, plistlib, re, shutil, subprocess, sys, tempfile, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# 不放在「文稿」下面：重新编译后系统会当成新 app 再问一次授权，app 就卡在那里
WORK = os.path.join(os.path.realpath(tempfile.gettempdir()), "enban-accept")
os.makedirs(WORK, exist_ok=True)
DOMAIN = f"io.github.muneakira6.enban.test{os.getpid()}"


def isolated(source):
    """拷一份 app，换个标识重新签名。每次运行各用各的，同时跑几项不会串。"""
    folder = os.path.join(WORK, f"run-{os.getpid()}")
    target = os.path.join(folder, "Enban.app")
    shutil.copytree(source, target, symlinks=True)
    subprocess.run(["plutil", "-replace", "CFBundleIdentifier", "-string", DOMAIN, target + "/Contents/Info.plist"], check=True)
    subprocess.run(["codesign", "-f", "-s", "-", target], check=True, capture_output=True)

    def clean():
        shutil.rmtree(folder)
        subprocess.run(["defaults", "delete", DOMAIN], capture_output=True)
        time.sleep(0.5)                     # 系统稍后才写盘，会留下一个空文件
        plist = os.path.expanduser(f"~/Library/Preferences/{DOMAIN}.plist")
        if os.path.exists(plist):
            os.remove(plist)

    atexit.register(clean)
    return target


APP = isolated(os.path.join(ROOT, "build/Enban.app"))

TOOL = os.path.join(WORK, "tool")
SOURCE = os.path.join(ROOT, "Tests/tool.swift")
if not os.path.exists(TOOL) or os.path.getmtime(TOOL) < os.path.getmtime(SOURCE):
    subprocess.run(["swiftc", "-O", SOURCE, "-o", TOOL], check=True)

KEY = dict(space=49, enter=36, esc=53, left=123, right=124, down=125, up=126, f5=96, f6=97, period=47, e=14, w=13, q=12, t=17, f=3, tab=48)


class App:
    """开着的一个 app。状态从 ENBAN_LOG 里读。"""

    def __init__(self, folder=None, *args, volume=0, app=APP):
        fd, self.log = tempfile.mkstemp(suffix=".log", dir=WORK)
        os.close(fd)
        self.binary = os.path.join(os.path.realpath(app), "Contents/MacOS/Enban")
        before = set(self.pids())
        self.launched = time.time()
        command = ["open", "-g", "-n", "--env", f"ENBAN_LOG={self.log}", "-a", app] + ([folder] if folder else [])
        subprocess.run(command + ["--args", "-volume", str(volume), *args], check=True)
        while not (new := set(self.pids()) - before):
            time.sleep(0.02)
        self.pid = new.pop()

    def pids(self):
        """只认这一份 app 的进程，同时开着别的不会弄混。"""
        rows = subprocess.run(["ps", "-axo", "pid=,comm="], capture_output=True, text=True).stdout.splitlines()
        return [int(r.split(None, 1)[0]) for r in rows if r.split(None, 1)[1] == self.binary]

    def lines(self):
        return open(self.log, encoding="utf-8", errors="replace").read().splitlines()

    def state(self):
        """最后一次的状态；time 用每秒一行的那个补上。"""
        result = dict(phase="none", title=-1, menu=False, chapter=-1, time=0, length=0)
        for line in self.lines():
            if m := re.search(r" state (\S+) title (-?\d+)/(\d+) menu (\w+) chapter (-?\d+)/(\d+) time (\d+)/(\d+) audio (-?\d+)/(\d+)", line):
                g = m.groups()
                result = dict(phase=g[0], title=int(g[1]), titles=int(g[2]), menu=g[3] == "true", chapter=int(g[4]),
                              chapters=int(g[5]), time=int(g[6]), length=int(g[7]), audio=int(g[8]), tracks=int(g[9]))
            elif m := re.search(r" time (\d+)$", line):
                result["time"] = int(m[1])
        return result

    def wait(self, test, timeout=30):
        end = time.time() + timeout
        while time.time() < end:
            if test(state := self.state()):
                return state
            time.sleep(0.1)
        return None

    def key(self, name, *modifiers):
        subprocess.run([TOOL, "key", str(self.pid), str(KEY[name]), *modifiers], check=True)

    def window(self):
        out = subprocess.run([TOOL, "window", str(self.pid)], capture_output=True, text=True).stdout.split()
        return [int(v) for v in out] if out else None

    def press(self, label):
        """按窗口里的按钮，不动指针。label 是名字的一部分。"""
        return subprocess.run([TOOL, "press", str(self.pid), label]).returncode == 0

    def mouse(self, action, x, y):
        """action 是 pmove 或 pclick；x、y 是窗口里的比例，左上为原点。不动真的指针。"""
        number, left, top, width, height = self.window()
        subprocess.run([TOOL, action, str(self.pid), str(number), str(left + width * x), str(top + height * y)], check=True)

    def float(self):
        """浮在最前。窗口被别的窗口完全盖住时系统不刷新它，截到的是旧画面。"""
        self.key("t", "cmd", "opt")

    def shot(self, name):
        path = os.path.join(WORK, name + ".png")
        subprocess.run(["screencapture", "-x", "-o", "-l", str(self.window()[0]), path], check=True)
        return path

    def alive(self):
        return self.pid in self.pids()

    def quit(self):
        """⌘Q，返回到进程消失用了几秒；10 秒没退就强杀，返回 None。"""
        start = time.time()
        self.key("q", "cmd")
        while time.time() - start < 10:
            if not self.alive():
                return time.time() - start
            time.sleep(0.01)
        subprocess.run(["kill", "-9", str(self.pid)])
        return None


def patches(path, y):
    """四块各取中心一个像素。y 是高度的比例，避开标题栏和秒数。"""
    from PIL import Image
    image = Image.open(path).convert("RGB")
    w, h = image.size
    return [image.getpixel((int(w * (i + 0.5) / 4), int(h * y))) for i in range(4)]


def v1(root, reference, parallel="3"):
    """逐张打开，回顶层菜单，按右、下、确认，和 tools/menu_check.py 的结果（JSON 行）比落在哪一章。"""
    from concurrent.futures import ThreadPoolExecutor
    import threading
    expected = {r["disc"]: r for r in (json.loads(l) for l in open(reference) if l.startswith("{"))}
    launching = threading.Lock()

    def one(disc):
        with launching:                     # 靠前后的进程列表认新进程，不能同时启动
            app = App(disc)
        name = os.path.relpath(disc, root)
        try:
            for _ in range(20):             # 警告期间碟不让回菜单，隔 5 秒再试
                app.key("f5")
                if menu := app.wait(lambda s: s["title"] == 0 and s["menu"], 5):
                    break
            if not menu:
                return name, "FAIL", f"到不了顶层菜单 {app.state()}"
            time.sleep(19)                  # 和 menu_check.py 一样；有的菜单开场动画很长，放完才收按键
            for key, pause in (("right", 0.6), ("down", 1.6), ("enter", 8)):
                app.key(key)
                time.sleep(pause)
            got, want = app.state(), expected[disc].get("after", {})
            same = got["title"] == want.get("title") and (got["title"] == 0 or got["chapter"] == want.get("ch"))
            return name, "PASS" if same else "FAIL", f"标题 {got['title']} 章 {got['chapter']}，对照 标题 {want.get('title')} 章 {want.get('ch')}"
        finally:
            app.quit()

    with ThreadPoolExecutor(int(parallel)) as pool:
        rows = []
        for row in pool.map(one, sorted(expected)):
            rows.append(row)
            print(*row, sep="  ", flush=True)
    jumped = [r for r in rows if not r[2].startswith("标题 0")]
    print(f"{sum(r[1] == 'PASS' for r in rows)}/{len(rows)} 和对照一致，其中 {len(jumped)} 张跳走了")


def v2(disc):
    """颜色：合成碟的正片和同一段流在 QuickTime 里比。disc 用 make_disc.py 做。"""
    movie = os.path.join(WORK, "patch.mov")
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", "2", "-i", os.path.join(disc, "BDMV/STREAM/00001.m2ts"), "-t", "20",
                    "-map", "0:v", "-c", "copy", movie], check=True)
    app = App(disc)
    app.wait(lambda s: s["title"] == 1 and s["time"] > 2000)
    ours = patches(app.shot("v2_enban"), 0.4)
    app.quit()
    subprocess.run(["open", "-g", "-a", "QuickTime Player", movie], check=True)
    time.sleep(3)
    # 停在 0 秒时还没有画面（流从 0.007 秒开始），跳到中间再截
    subprocess.run(["osascript", "-e", 'tell application "QuickTime Player" to set current time of document "patch.mov" to 5'], check=True)
    time.sleep(2)
    pid = subprocess.run(["pgrep", "-x", "QuickTime Player"], capture_output=True, text=True).stdout.split()[0]
    window = subprocess.run([TOOL, "window", pid], capture_output=True, text=True).stdout.split()[0]
    path = os.path.join(WORK, "v2_quicktime.png")
    subprocess.run(["screencapture", "-x", "-o", "-l", window, path], check=True)
    theirs = patches(path, 0.4)
    subprocess.run(["osascript", "-e", 'tell application "QuickTime Player" to close (every document whose name is "patch.mov") saving no'], capture_output=True)
    worst = max(abs(a - b) for x, y in zip(ours, theirs) for a, b in zip(x, y))
    print("enban    ", ours)
    print("QuickTime", theirs)
    print("PASS" if worst <= 2 else "FAIL", "最大差", worst)


def v3(disc, title="0"):
    """碟的菜单也换了颜色：同一画面开、关颜色设置各截一张，比较每个像素的变化。"""
    from PIL import Image, ImageChops
    for name, args in (("on", []), ("off", ["-rawColor", "YES"])):
        app = App(disc, *args)
        while not app.wait(lambda s: s["menu"] and s["title"] == 0, 5):
            app.key("f5")
        time.sleep(15)                      # 等菜单的动画放完
        app.shot(f"v3_{name}")
        app.quit()
    on, off = (Image.open(os.path.join(WORK, f"v3_{n}.png")).convert("RGB") for n in ("on", "off"))
    print("开", on.size, "关", off.size, "有变化的范围", ImageChops.difference(on, off).getbbox())
    print("截图在", WORK)


def v4(disc):
    """快捷键逐条按（合成碟，章节在 0、60、125、300 秒）。全屏那几条会占屏幕，最后用真鼠标量控制条停留。"""
    app = App(disc)
    rows = []

    def last(word):
        return next((l.split(None, 1)[1] for l in reversed(app.lines()) if f" {word} " in l), "")

    def check(name, ok, seen):
        rows.append(ok)
        print("PASS" if ok else "FAIL", name, "|", seen, flush=True)

    def press(*keys, wait=1.2):
        app.key(*keys)
        time.sleep(wait)
        return app.state()

    assert app.wait(lambda s: s["title"] == 1 and s["time"] > 3000, 30)
    check("空格 暂停", press("space")["phase"] == "paused", app.state()["phase"])
    for name, key, delta in (("⌥⌘→ 进 5 秒", "right", 5000), ("⌥⌘← 退 5 秒", "left", -5000)):
        before = app.state()["time"]
        after = press(key, "cmd", "opt", wait=2.5)
        # 暂停着量，读数是静止的。只能跳到关键帧（最多早 1 秒），跳完还要放一小段才停得住，所以做不到正好 5 秒
        moved = after["time"] - before
        check(name + "，仍然暂停", abs(moved - delta) <= 1500 and after["phase"] == "paused", f"{moved} 毫秒 {after['phase']}")
    check("空格 继续", press("space")["phase"] == "playing", app.state()["phase"])
    time.sleep(2.5)
    check("⌘→ 下一章", press("right", "cmd")["chapter"] == 1, app.state()["chapter"])
    for target in (2, 2, 2, 4.2, 4.2, 4.2):       # 分界是 3 秒，两边各量 3 次
        # 回到第 2 章开头，等到进了本章 target 秒再按
        app.wait(lambda s: s["chapter"] == 1 or app.key("right", "cmd") or time.sleep(1), 10)
        app.wait(lambda s: s["time"] - 60_000 > 3600, 10)
        app.key("left", "cmd")
        time.sleep(target)
        press("left", "cmd")
        seen = re.search(r"previous chapter 1 at (\d+) -> (\d+)", last("previous"))
        into, to = int(seen[1]) - 60_000, int(seen[2])
        check("⌘← 上一章", to == (0 if into < 3000 else 1) and app.state()["chapter"] == to, f"进入本章 {into} 毫秒时按 → 第 {to + 1} 章")
    for name, key, expected in (("⌘↑ 音量", "up", [10, 20, 30]), ("⌘↓ 音量", "down", [20, 10, 0])):
        for value in expected:
            press(key, "cmd", wait=0.4)
            check(name, last("volume") == f"volume {value} muted false", last("volume"))
    press("down", "cmd", "opt", wait=0.4)
    check("⌥⌘↓ 静音", last("volume").endswith("muted true"), last("volume"))
    press("up", "cmd", wait=0.4)
    check("静音时调音量会解除静音", last("volume") == "volume 10 muted false", last("volume"))
    press("down", "cmd", wait=0.4)
    check("F6 没有弹出菜单时有提示", bool(press("f6")) and "notice" in last("notice"), last("notice"))
    for _ in range(3):
        press("right", "cmd")
    check("最后一章再按下一章，按碟的流程走", app.wait(lambda s: s["menu"], 10) is not None, app.state()["title"])
    app.key("space")                        # 菜单里不让停，应当只有提示
    time.sleep(0.5)
    check("菜单里按空格有提示、不停", app.state()["phase"] == "playing" and "show" in last("notice"), last("notice"))
    subprocess.run(["open", "-g", "-a", APP, disc], check=True)
    time.sleep(3)
    check("再打开正在放的同一张，什么都不做", app.state()["menu"] and any("same disc" in l for l in app.lines()), app.state()["title"])
    press("period", "cmd")
    press("space")
    app.wait(lambda s: s["title"] == 1 and s["time"] > 1000, 30)
    check("F5 顶层菜单", press("f5", wait=2)["menu"], app.state())
    press("right", "cmd", wait=0.5)
    check("菜单里按下一章有提示、不跳", "show" in last("notice") and app.state()["menu"], last("notice"))
    before = app.window()
    check("⌘. 停止", press("period", "cmd")["phase"] == "stopped", app.state()["phase"])
    state = press("space", wait=2)
    check("停止后按空格从开场放", state["title"] == 2 and state["time"] < 4000, state)
    press("t", "cmd", "opt", wait=0.4)
    check("⌥⌘T 浮在最前", last("float") == "float true", last("float"))
    press("f", "cmd", "ctrl", wait=3)
    check("⌃⌘F 进全屏", last("fullscreen") == "fullscreen true", last("fullscreen"))
    press("esc", wait=3)
    check("esc 退全屏，窗口回到原处", last("fullscreen") == "fullscreen false" and app.window() == before, (last("fullscreen"), app.window(), before))
    number, x, y, w, h = app.window()
    app.wait(lambda s: s["title"] == 1 and s["time"] > 1000, 30)
    for i in range(3):
        for step in range(5):
            subprocess.run([TOOL, "move", str(x + w * 0.4 + step * 9 + i), str(y + h * 0.4)])
        time.sleep(3)
        after = float(re.search(r"hide ([\d.]+)", last("controls"))[1])
        check("控制条停留 2.0 秒", abs(after - 2) <= 0.1, f"最后一次移动后 {after} 秒开始消失")
    subprocess.run([TOOL, "move", str(x + w * 0.3), str(y + h - 24)])
    time.sleep(4)
    check("停在控制条上不消失", "show" in last("controls"), last("controls"))
    subprocess.run([TOOL, "move", str(x + w / 2), str(y + h + 40)])
    time.sleep(0.5)
    check("离开窗口马上消失", "hide" in last("controls"), last("controls"))
    check("⌘E 关闭这张碟", press("e", "cmd")["phase"] == "idle", app.state()["phase"])
    app.key("w", "cmd")
    time.sleep(2)
    check("⌘W 关窗口就退出", not app.alive(), "进程没了" if not app.alive() else "还在")
    print(f"{sum(rows)}/{len(rows)}", "PASS" if all(rows) else "FAIL")


def gestures(disc):
    """按住键不放、触控板的滑动和捏合、⇧＋拖（合成碟）。占屏幕：用真鼠标，捏合那几条会进全屏。"""
    app, rows = App(disc), []

    def last(word):
        return next((l.split(None, 1)[1] for l in reversed(app.lines()) if f" {word} " in l), "")

    def check(name, expected, word):
        rows.append(last(word) == expected)
        print("PASS" if rows[-1] else "FAIL", name, "|", last(word), flush=True)

    def send(action, x, y, *rest, wait=0.6):
        """x、y：正数从左上算，负数从右下算。"""
        _, left, top, width, height = app.window()
        point = [str(left + (x if x >= 0 else width + x)), str(top + (y if y >= 0 else height + y))]
        subprocess.run([TOOL, action, *point, *map(str, rest)], check=True)
        time.sleep(wait)

    assert app.wait(lambda s: s["title"] == 1 and s["time"] > 3000, 30)
    seen = len(app.lines())
    subprocess.run([TOOL, "hold", str(app.pid), "49"], check=True)
    time.sleep(1)
    changes = [l for l in app.lines()[seen:] if " state " in l]
    rows.append(len(changes) == 1 and app.state()["phase"] == "paused")
    print("PASS" if rows[-1] else "FAIL", "空格按住不放只算一下 |", len(changes), app.state()["phase"])
    app.key("space")
    time.sleep(1)
    app.float()
    subprocess.run(["open", "-a", APP], check=True)                 # 不在前台时，第一下点击只是把它叫到前台
    time.sleep(1)
    app.mouse("pmove", 0.5, 0.5)                                    # 叫出控制条
    send("swipe", -110, -24, 0, 30)
    check("音量条上往上滑 30 点", "volume 30 muted false", "volume")
    send("swipe", -152, -24, 20, 0)
    check("音量减键上往右滑 20 点", "volume 50 muted false", "volume")
    send("swipe", -110, -24, 0, -40)
    check("音量条上往下滑 40 点", "volume 10 muted false", "volume")
    send("swipe", 300, 300, 0, 30)
    check("画面上滑，没有作用", "volume 10 muted false", "volume")
    send("swipe", -110, -24, 0, 30, "wheel")
    check("音量条上用滚轮，没有作用", "volume 10 muted false", "volume")
    send("pan", 500, 300, 60, 20)
    check("⇧＋拖右 60 下 20，只往右", "pan 60 0", "pan")
    send("pan", 500, 300, 5, 40)
    check("接着往下 40", "pan 60 -40", "pan")
    send("pan", 500, 300, 0, 0)
    check("⇧＋双击回正中", "pan 0 0", "pan")
    send("pan", 500, 300, 9, 0)
    check("离正中 9 点，吸回去", "pan 0 0", "pan")
    send("pinch", 500, 300, 0.2, wait=3)
    check("张开 0.2，不够", "", "fullscreen")
    send("pinch", 500, 300, 0.4, "shift", wait=3)
    check("⇧＋张开，不进全屏", "", "fullscreen")
    send("pinch", 500, 300, 0.4, wait=3)
    check("张开 0.4 进全屏", "fullscreen true", "fullscreen")
    send("pinch", 500, 300, -0.4, wait=3)
    check("收拢 0.4 退全屏", "fullscreen false", "fullscreen")
    app.quit()
    print(f"{sum(rows)}/{len(rows)}", "PASS" if all(rows) else "FAIL")


def set_position(disc, title, milliseconds):
    """直接写一条「上次看到哪」。碟的认法和 Disc.identifier 一样。"""
    lists = os.path.join(disc, "BDMV/PLAYLIST")
    digest = hashlib.sha256(open(os.path.join(disc, "BDMV/MovieObject.bdmv"), "rb").read())
    for name in sorted(n for n in os.listdir(lists) if n.lower().endswith(".mpls")):
        digest.update(open(os.path.join(lists, name), "rb").read())
    value = json.dumps({digest.hexdigest()[:32]: {"title": title, "time": milliseconds, "saved": 0}}).encode()
    subprocess.run(["defaults", "write", DOMAIN, "positions", "-data", value.hex()], check=True)


def v5(disc):
    """看到 1 小时处退出，再开同一张，点「继续」，回到前后 5 秒内；不点就照碟的流程走。"""
    subprocess.run(["defaults", "delete", DOMAIN, "positions"], capture_output=True)
    app = App(disc)
    while not app.wait(lambda s: s["title"] == 0 and s["menu"], 5):
        app.key("f5")
    time.sleep(19)
    app.key("enter")
    app.wait(lambda s: s["length"] > 3_700_000)
    while app.state()["time"] < 3_600_000:
        app.key("right", "cmd")
        time.sleep(1.5)
    left = app.state()
    app.quit()
    again = App(disc)
    offered = again.wait(lambda s: any("resume offered" in l for l in again.lines()), 10)
    start = time.time()
    clicked = offered and again.press(TIME_TEXT(left["time"])[:4])
    back = again.wait(lambda s: s["title"] == left["title"] and s["time"] >= left["time"] - 5000, 90)
    time.sleep(4)                           # 跳转时先显示目标，过几秒才是 VLC 真的放到的地方
    settled = again.state()
    again.quit()
    third = App(disc)                       # 不点：10 秒后按钮消失，照常放警告
    time.sleep(12)
    flow = third.state()
    third.quit()
    print("退出时", left["title"], TIME_TEXT(left["time"]), "再开后", back and (back["title"], TIME_TEXT(back["time"])), f"用了 {time.time() - start:.0f} 秒", "不点时", flow["title"], flow["time"])
    print("PASS" if clicked and back and abs(back["time"] - left["time"]) <= 5000 and 0 < settled["time"] - back["time"] < 6000 and flow["time"] < 60_000 else "FAIL")


def positions():
    """记下的「上次看到哪」：{碟的编号: (标题, 毫秒)}。"""
    data = plistlib.loads(subprocess.run(["defaults", "export", DOMAIN, "-"], capture_output=True).stdout).get("positions", b"{}")
    return {k: (v["title"], v["time"]) for k, v in json.loads(data).items()}


def popup(disc, title="1"):
    """弹出菜单开没开认得对不对：F6 打开 → 按「下、确认」选一项 → 再按 F6。菜单和认的一致时，最后一次一定是打开。"""
    set_position(disc, int(title), 120_000)
    app = App(disc)
    app.wait(lambda s: any("resume offered" in l for l in app.lines()), 15)
    app.press("0:02:00")
    app.wait(lambda s: s["length"] > 300_000 and s["time"] >= 115_000, 60)
    time.sleep(3)

    def is_open():
        return [l for l in app.lines() if " popup " in l][-1].endswith("true")

    seen = []
    for key, pause in (("f6", 1.5), ("f6", 1.5), ("f6", 1.5), ("down", 0.6), ("enter", 3)):
        app.key(key)
        time.sleep(pause)
        seen.append(is_open())
    app.quit()
    print("F6 三次", seen[:3], "选一项之后", seen[4])
    print("PASS" if seen[:3] == [True, False, True] else "FAIL")


def switch(first, second):
    """放着一张时换另一张：旧的位置记在旧碟上，不能串到新碟。再试一张 index.bdmv 坏了的，要说明原因。"""
    subprocess.run(["defaults", "delete", DOMAIN, "positions"], capture_output=True)
    set_position(first, 1, 300_000)
    app = App(first)
    app.wait(lambda s: any("resume offered" in l for l in app.lines()), 15)
    app.press("0:05:00")
    app.wait(lambda s: s["time"] >= 300_000 and s["length"] > 400_000, 60)
    time.sleep(3)
    subprocess.run(["open", "-g", "-a", APP, second], check=True)
    app.wait(lambda s: s["time"] < 60_000 and s["phase"] == "playing", 30)
    time.sleep(3)
    app.quit()
    time.sleep(1)
    saved = positions()
    print("记下的", saved)
    broken = os.path.join(WORK, "broken-disc")
    os.makedirs(os.path.join(broken, "BDMV/PLAYLIST"), exist_ok=True)
    open(os.path.join(broken, "BDMV/index.bdmv"), "wb").close()
    open(os.path.join(broken, "BDMV/MovieObject.bdmv"), "wb").close()
    app = App(broken)
    time.sleep(6)
    alerts = [l for l in app.lines() if " alert " in l]
    print("坏碟", alerts, app.state()["phase"])
    app.quit()
    print("PASS" if len(saved) == 1 and alerts and "does not exist" not in alerts[0] else "FAIL")


def TIME_TEXT(ms):
    return f"{ms // 3600000}:{ms // 60000 % 60:02}:{ms // 1000 % 60:02}"


def resume_all(root, reference):
    """每张碟都写一条「标题 N、5 分 0 秒」，打开后点「继续」，看能不能自动回去、用了多久。标题 N 用 menu_check.py 的结果。"""
    good, total = 0, 0
    for row in sorted((json.loads(l) for l in open(reference) if l.startswith("{")), key=lambda r: r["disc"]):
        title = row.get("after", {}).get("title")
        if not title:
            continue
        total += 1
        set_position(row["disc"], title, 300_000)
        app = App(row["disc"])
        app.wait(lambda s: any("resume offered" in l for l in app.lines()), 15)
        pressed, start = app.press("0:05:00"), time.time()
        back = app.wait(lambda s: s["title"] == title and 295_000 <= s["time"] <= 312_000, 75)
        good += back is not None
        print("PASS" if back else "手动", os.path.relpath(row["disc"], root), f"{time.time() - start:.0f} 秒" if back else (pressed, app.state(), [l for l in app.lines() if "notice" in l][:1]), sep="  ", flush=True)
        app.quit()
    print(f"自动回到上次的地方 {good}/{total}")


def v6(disc, times="10"):
    """退出：播放中、菜单中、暂停中各关 N 次，再加刚打开就关。每次 2 秒内进程要消失。"""
    crash = os.path.expanduser("~/Library/Logs/DiagnosticReports")
    before = set(f for f in os.listdir(crash) if f.startswith("Enban"))

    def playing(app):
        assert app.wait(lambda s: s["title"] == 1 and s["time"] > 1000)

    def menu(app):
        playing(app)
        app.key("f5")
        assert app.wait(lambda s: s["menu"])
        time.sleep(1)

    def paused(app):
        playing(app)
        app.key("space")
        assert app.wait(lambda s: s["phase"] == "paused")

    ok = True
    for name, prepare in (("播放中", playing), ("菜单中", menu), ("暂停中", paused), ("刚打开", lambda app: None)):
        result = []
        for _ in range(int(times)):
            app = App(disc)
            prepare(app)
            result.append(app.quit())
            forced = any("stop 超时" in line for line in app.lines())
            ok = ok and result[-1] is not None and result[-1] < 2
            if forced:
                print("  靠超时结束的一次", app.log)
        print(name, " ".join("卡死" if r is None else f"{r:.2f}" for r in result), "秒")
    left = app.pids()
    crashes = set(f for f in os.listdir(crash) if f.startswith("Enban")) - before
    print("PASS" if ok and not left and not crashes else "FAIL", "残留进程", left, "崩溃记录", sorted(crashes))


def v7(missing, encrypted, notdisc):
    """放不了的三种：缺文件、保护后端缺失、没有碟结构。各自写明原因，不是黑屏。"""
    ok = True
    for folder, expected in ((missing, "alert missing"), (encrypted, "alert needsAACS"), (notdisc, "alert notDisc")):
        app = App(folder, "-EnbanAACSProviderPath", "")     # 不使用后端；没设过的话，装着 MakeMKV 就会自动用它
        time.sleep(4)
        lines = [l for l in app.lines() if " alert " in l]
        ok = ok and any(expected in l for l in lines)
        print(os.path.basename(folder), lines, app.state()["phase"], app.shot("v7_" + expected.split()[1]))
        app.quit()
        if app.alive():
            subprocess.run(["kill", "-9", str(app.pid)])
    print("PASS" if ok else "FAIL")


def v8(disc):
    """不依赖包外的库：otool 查引用，放碟时 lsof 查实际加载的。"""
    binaries = [os.path.join(d, f) for d, _, fs in os.walk(APP) for f in fs if f.endswith(".dylib") or "/MacOS" in d]
    outside = set()
    for b in binaries:
        for line in subprocess.run(["otool", "-L", b], capture_output=True, text=True).stdout.splitlines()[1:]:
            ref = line.split()[0]
            if not ref.startswith(("/usr/lib/", "/System/Library/", "@rpath/libvlc", ".libs/lib")):
                outside.add((os.path.basename(b), ref))
    app = App(disc)
    app.wait(lambda s: s["title"] == 1 and s["time"] > 1000)
    files = [line.split(None, 8)[-1] for line in subprocess.run(["lsof", "-p", str(app.pid)], capture_output=True, text=True).stdout.splitlines()]
    app.quit()
    libs = [f for f in files if f.endswith((".dylib", ".so"))]
    bad = [f for f in libs if not f.startswith((APP, "/usr/lib/", "/System/"))]
    print(f"otool：{len(binaries)} 个二进制，包外引用 {sorted(outside)}")
    print(f"lsof：加载了包内的库 {sum(f.startswith(APP) for f in libs)} 个，包外的 {bad}")
    print("PASS" if not outside and not bad and libs else "FAIL")


def v9(times="3"):
    """新拷一份 app 首次启动，5 秒内出窗口。"""
    result = []
    for i in range(int(times)):
        copy = os.path.join(WORK, f"copy{time.time_ns()}", "Enban.app")
        shutil.copytree(APP, copy, symlinks=True)
        app = App(app=copy)
        while not app.window():
            time.sleep(0.02)
        result.append(time.time() - app.launched)
        app.quit()
        shutil.rmtree(os.path.dirname(copy))
    print("到出窗口", " ".join(f"{r:.2f}" for r in result), "秒")
    print("PASS" if max(result) < 5 else "FAIL")


def v10(disc, minutes="180", minimized=""):
    """连续放：记内存、播放进度和实际时间的差、迟到的画面和声音。第三个参数写 minimized 就最小化着放。"""
    def footprint(pid):
        text = subprocess.run(["footprint", "-p", str(pid)], capture_output=True, text=True).stdout
        value, unit = re.search(r"Footprint: ([\d.]+) (\w+)", text).groups()
        return float(value) * {"KB": 1 / 1024, "MB": 1, "GB": 1024}[unit]

    app = App(disc)
    while not app.wait(lambda s: s["title"] == 0 and s["menu"], 5):
        app.key("f5")
    time.sleep(19)
    app.key("enter")
    first = app.wait(lambda s: s["length"] > 600_000 and s["time"] > 1000, 60)
    if minimized:
        subprocess.run([TOOL, "key", str(app.pid), "46", "cmd"], check=True)     # ⌘M
    else:
        app.float()                         # 被别的窗口盖住时系统不刷新画面，就看不出卡不卡
    base, start, memory = first["time"], time.time(), []
    while time.time() - start < float(minutes) * 60 and app.alive():
        time.sleep(30)
        state = app.state()
        if state["title"] != first["title"]:
            break                                                                # 放完了，回到菜单
        memory.append(footprint(app.pid))
        lag = (time.time() - start) - (state["time"] - base) / 1000
        if len(memory) % 10 == 1:
            print(f"{(time.time() - start) / 60:6.1f} 分  位置 {TIME_TEXT(state['time'])}  落后 {lag:+.1f} 秒  内存 {memory[-1]:.0f} MB", flush=True)
    lines = app.lines()
    print("最后", app.state(), "进程还在", app.alive())
    late = {k: sum(k in l for l in lines) for k in ("too late to be displayed", "playback too late", "playback too early", "timing screwed", "underflow", "AudioUnitStart failed")}
    print("日志", late)
    third = max(1, len(memory) // 3)
    early, end = sum(memory[:third]) / third, sum(memory[-third:]) / third
    print(f"内存 前三分之一平均 {early:.0f} MB，后三分之一平均 {end:.0f} MB，最大 {max(memory):.0f} MB；落后 {lag:+.1f} 秒")
    app.quit()


def v11(encrypted):
    """受保护的碟交给外部 provider。encrypted 用 make_disc.py --encrypted 做，provider 用 fake_provider.c，都不含真的加密。"""
    def build(name, *flags, source=os.path.join(ROOT, "Tests/fake_provider.c"), arch="arm64"):
        path = os.path.join(WORK, f"fake-{name}.dylib")
        subprocess.run(["clang", "-dynamiclib", "-arch", arch, *flags, source, "-o", path], check=True)
        return path

    def alert(app, timeout=20):
        end = time.time() + timeout
        while time.time() < end:
            if found := [l.split(" alert ")[1] for l in app.lines() if " alert " in l]:
                return found[0]
            time.sleep(0.1)
        return "没有提示"

    empty, text = os.path.join(WORK, "empty.c"), os.path.join(WORK, "fake-text.dylib")
    open(empty, "w").write("int enban_nothing;\n")
    noopen = os.path.join(WORK, "noopen.c")
    open(noopen, "w").write("int aacs_decrypt_unit(void *aacs, unsigned char *unit) { return 0; }\n")
    open(text, "w").write("不是动态库\n")
    bdplus = os.path.join(WORK, "bdplus")
    shutil.rmtree(bdplus, ignore_errors=True)
    os.makedirs(os.path.join(bdplus, "BDSVM"))
    open(os.path.join(bdplus, "BDSVM/00000.svm"), "w").close()
    for name in ("BDMV", "AACS"):
        os.symlink(os.path.join(os.path.abspath(encrypted), name), os.path.join(bdplus, name))
    good = build("good")

    ok = True
    for name, disc, provider, expected, *bdplus_provider in (
        ("不使用后端", encrypted, "", "needsAACS"),
        ("文件不存在", encrypted, os.path.join(WORK, "none.dylib"), "backendUnavailable"),
        ("不是绝对路径", encrypted, "libaacs.dylib", "backendUnavailable"),
        ("不是动态库", encrypted, text, "backendFailed"),
        ("架构不对", encrypted, build("x86", arch="x86_64"), "backendFailed"),
        ("缺符号", encrypted, build("empty", source=empty), "backendFailed"),
        ("缺打开入口", encrypted, build("noopen", source=noopen), "backendFailed"),
        ("只有 AACS 的 BD+ 碟", bdplus, good, "needsBDPlus"),
        ("provider 只说打不开", encrypted, build("e1", "-DRESULT=-1"), "backendRefused"),
        ("没有配置文件", encrypted, build("e2", "-DRESULT=-2"), "authorizationUnavailable"),
        ("没有可用的密钥", encrypted, build("e3", "-DRESULT=-3"), "authorizationUnavailable"),
        ("没有证书", encrypted, build("e4", "-DRESULT=-4"), "authorizationUnavailable"),
        ("证书被吊销", encrypted, build("e5", "-DRESULT=-5"), "certificateRevoked"),
        ("和光驱通信失败", encrypted, build("e6", "-DRESULT=-6"), "backendRefused"),
        ("VLC 不认识的错误码", encrypted, build("e99", "-DRESULT=99"), "stillEncrypted"),
        ("一开始就不还原", encrypted, build("dead", "-DFAIL_AFTER=0"), "stillEncrypted"),
        ("放到一半失灵", encrypted, build("late", "-DFAIL_AFTER=1500"), "protectionBackendDisconnected"),
        ("BD+ 初始化失败", bdplus, good, "backendFailed", build("bdplus-fail", "-DBDPLUS_FAIL")),
    ):
        args = ["-EnbanAACSProviderPath", provider] + (["-EnbanBDPlusProviderPath", bdplus_provider[0]] if bdplus_provider else [])
        app = App(disc, *args)
        got = alert(app)
        time.sleep(0.5)
        phase = app.state()["phase"]
        ok = ok and got == expected and phase in ("none", "failed")
        print("ok  " if got == expected else "不对", name, got, phase, flush=True)
        app.quit()
        if app.alive():
            subprocess.run(["kill", "-9", str(app.pid)])

    # 不重开 app 换后端，下次开碟就用新的。每步换一个文件夹：正在放的是同一张时不会重开
    app = None
    for number, (step, provider, expected) in enumerate((("好用的", good, None), ("换成证书被吊销的", build("e5", "-DRESULT=-5"), "certificateRevoked"),
                                                         ("换成不使用", "", "needsAACS"), ("换回好用的", good, None))):
        folder = os.path.join(WORK, f"switch-{number}")
        shutil.rmtree(folder, ignore_errors=True)
        os.makedirs(folder)
        for name in ("BDMV", "AACS"):
            os.symlink(os.path.join(os.path.abspath(encrypted), name), os.path.join(folder, name))
        subprocess.run(["defaults", "write", DOMAIN, "EnbanAACSProviderPath", provider], check=True)
        time.sleep(0.5)
        seen = len(app.lines()) if app else 0
        if app:
            subprocess.run(["open", "-g", "-a", APP, folder], check=True)
        else:
            app = App(folder)
        got, end = "没有结果", time.time() + 20
        while got == "没有结果" and time.time() < end:
            time.sleep(0.1)
            for line in app.lines()[seen:]:
                if " alert " in line:
                    got = line.split(" alert ")[1]
                elif re.search(r" state playing title 1/", line):
                    got = None
        ok = ok and got == expected
        print("ok  " if got == expected else "不对", f"不重开 app，{step}：", got or "放出来了", flush=True)
        if got:
            app.press("OK") or app.press("好")
            time.sleep(1)
    app.quit()
    subprocess.run(["defaults", "delete", DOMAIN, "EnbanAACSProviderPath"], check=True)

    for tag, disc, args in (("AACS", encrypted, ["-EnbanAACSProviderPath", good]),
                            ("BD+", bdplus, ["-EnbanAACSProviderPath", good, "-EnbanBDPlusProviderPath", good])):
        app = App(disc, *args)
        steps = [("警告放完进正片", app.wait(lambda s: s["title"] == 1 and s["time"] > 3000))]
        app.key("right", "cmd")
        steps.append(("下一章", app.wait(lambda s: s["chapter"] == 1 and s["time"] > 61000)))
        app.key("f5")
        steps.append(("顶层菜单", app.wait(lambda s: s["title"] == 0 and s["menu"])))
        alerts = [l for l in app.lines() if " alert " in l]
        seconds = app.quit()
        for name, state in steps:
            print("ok  " if state else "不对", f"好用的 provider（{tag}）：" + name, state)
        print("提示", alerts, "退出", seconds, "秒")
        ok = ok and all(s for _, s in steps) and not alerts and seconds is not None and seconds < 2
    print("PASS" if ok else "FAIL")


def v13(root, parallel="3"):
    """跳过片头：root 下面每张碟，设置关着、开着各打开一次，最先到的菜单或正片要是同一个标题。"""
    from concurrent.futures import ThreadPoolExecutor
    import threading
    discs = sorted(folder for folder, inner, _ in os.walk(root) if os.path.exists(os.path.join(folder, "BDMV/index.bdmv")))
    launching = threading.Lock()

    def arrive(disc, setting):
        with launching:                     # 靠前后的进程列表认新进程，不能同时启动
            app = App(disc, "-skipOpening", setting)
        try:
            start = app.wait(lambda s: s["phase"] == "playing", 40) and time.time()
            # 有的碟把 First Play 也标成菜单类，它是最后一个标题
            state = app.wait(lambda s: s["length"] >= 120_000 or s["menu"] and s["title"] != s["titles"] - 1, 90)
            took = time.time() - (start or 0)
            time.sleep(4)                   # 到了之后不能再跳
            return state and state["title"], took, app.state()["title"], sum("segment skipped" in l for l in app.lines())
        finally:
            app.quit()

    def one(disc):
        (plain, slow, _, none), (skipped, fast, later, count) = arrive(disc, "NO"), arrive(disc, "YES")
        ok = plain is not None and plain == skipped == later and none == 0 and fast < 4
        return ok, os.path.relpath(disc, root), f"关 标题 {plain} {slow:.1f} 秒，开 标题 {skipped} {fast:.1f} 秒，跳了 {count} 段"

    with ThreadPoolExecutor(int(parallel)) as pool:
        rows = []
        for row in pool.map(one, discs):
            rows.append(row)
            print("PASS" if row[0] else "FAIL", *row[1:], sep="  ", flush=True)
    print(f"{sum(r[0] for r in rows)}/{len(rows)}")


if __name__ == "__main__":
    globals()[sys.argv[1]](*sys.argv[2:])
