# <img src="docs/images/icon.png" width="44" align="top" alt=""> Enban

[English](README.md) | [日本語](README.ja.md) | 简体中文 | [繁體中文](README.zh-Hant.md)

Enban 是一个免费开源的 macOS 蓝光播放器，碟上自带的菜单可以直接用。把碟放进光驱，或者打开拷到硬盘上的 BDMV 文件夹，它就像影碟机一样，从片头、菜单放到正片。原生支持 Apple 芯片。

![Enban 正在放片子，窗口下方是进度条和控制按钮](docs/images/player.webp)

<sub>画面是用 *Big Buck Bunny* 做的测试碟，© 2008 Blender Foundation，[CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)</sub>

- 菜单用鼠标和方向键都能操作，播放中的弹出菜单也能用。
- 颜色和 QuickTime Player 一致：用测试色块比，255 级里最多差 1 级。Enban 用的是 VLC 的内核，但在我的显示器上，VLC 自己放同样的红和绿要艳得多。
- 跳转后不闪灰、不花屏，0.1 秒内接着放。
- 只在画面需要时去隔行。我手里的 1080i 演唱会碟，画面大多其实是逐行的，不去动它，播放的功耗从 6.4 W 降到 0.65 W（M6 的 Mac mini）。
- 能从上次停下的地方接着看，碟不许直接跳标题时也行。
- 界面有简体中文、日语和英语。

## 替代 Blu-ray Player Pro

我以前用 Macgo 的 Blu-ray Player Pro 看碟。它不再维护了，我就做了这个开源替代。2026 年 12 月我查的时候，它的官网已经打不开；它又只有 Intel 版，而 Apple 说能跑各种 Intel 程序的 Rosetta [只提供到 macOS 27](https://developer.apple.com/documentation/apple-silicon/about-the-rosetta-translation-environment)。

Enban 的布局、快捷键和操作都照着它来，用惯它的人可以直接上手。代码和图片没有用它的。

名字来自日语的「円盤」，日本的影迷和乐迷用它称呼 DVD 和蓝光碟，也是「空飛ぶ円盤」（飞碟）里的那个词。

## 安装

需要 Apple 芯片的 Mac 和 macOS 14 以上。我只在 macOS 27 上测过。

1. 从[最新版本](https://github.com/MuneAkira6/enban/releases/latest)下载 `.dmg`，把 Enban 拖进「应用程序」。
2. 打开一次。Enban 没有做 Apple 的公证（要付费的开发者账号），所以 macOS 会拦下来。这时到「系统设置 → 隐私与安全」，点「仍要打开」（[Apple 的说明](https://support.apple.com/zh-cn/guide/mac-help/mh40616/mac)）。

安装包由 GitHub Actions 从这个仓库编译。想确认手里的文件是不是，可以运行：

```sh
gh attestation verify Enban-*.dmg --repo MuneAkira6/enban
```

## 能放什么

| | |
|---|---|
| 光驱里的碟、拷到硬盘上的文件夹 | 能。选包含 `BDMV` 的文件夹，或者 `BDMV` 本身 |
| ISO 镜像 | 先在访达里装载 |
| 加密的碟 | 要自己装 MakeMKV 或同类的库，[做法见下](#加密的蓝光碟怎么放) |
| 视频 | H.264、MPEG-2、VC-1。我测的几乎都是 H.264 |
| HDMV 菜单 | 能用 |
| BD-J（Java）菜单，好莱坞电影里很常见 | 不能用，会跳过菜单，直接放最长的标题 |
| 4K Ultra HD、蓝光 3D | 不支持 |

## 加密的蓝光碟怎么放

市面上卖的碟大多是加密的。Enban 不含解密代码，也不带密钥，它把碟交给你自己装的库来处理。最省事的是 [MakeMKV](https://www.makemkv.com/) 自带的那个：

1. 把 MakeMKV 装进「应用程序」文件夹，放在别处 Enban 找不到。
2. 打开一次 MakeMKV，开始 30 天试用，或者填注册码。
3. 打开 Enban，放入碟片。不用设置，大约 10 秒后自动开始放。

如果提示「保护后端打不开这张碟」，多半是试用期或注册码到期了，打开 MakeMKV 看一下。设置（<kbd>⌘</kbd> <kbd>,</kbd>）里能看到现在用的是哪个库，也可以换成 Homebrew 的 libaacs，或接口相同的其他库。libaacs 要自己准备密钥，有些光驱会拒绝它的证书。

这个办法我只确认了两张加密碟能开始放。你的碟放得怎么样，欢迎到 [Issues](https://github.com/MuneAkira6/enban/issues) 告诉我。能不能这样用，要看你所在地的法律。

## 快捷键

| | |
|---|---|
| 在菜单里移动、确认 | <kbd>←</kbd> <kbd>→</kbd> <kbd>↑</kbd> <kbd>↓</kbd>，<kbd>return</kbd> |
| 顶层菜单、弹出菜单 | <kbd>F5</kbd>，<kbd>F6</kbd> |
| 播放／暂停、停止 | <kbd>空格</kbd>，<kbd>⌘</kbd> <kbd>.</kbd> |
| 上一章、下一章 | <kbd>⌘</kbd> <kbd>←</kbd>，<kbd>⌘</kbd> <kbd>→</kbd> |
| 后退、前进 5 秒 | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>←</kbd>，<kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>→</kbd> |
| 音量、静音 | <kbd>⌘</kbd> <kbd>↑</kbd>，<kbd>⌘</kbd> <kbd>↓</kbd>，<kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>↓</kbd> |
| 全屏、浮在最前 | <kbd>⌃</kbd> <kbd>⌘</kbd> <kbd>F</kbd>，<kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>T</kbd> |
| 打开文件夹、打开光盘 | <kbd>⌘</kbd> <kbd>O</kbd>，<kbd>⌘</kbd> <kbd>D</kbd> |

## 已知的限制

- 蓝光只能跳到特定的帧，所以进退 5 秒实际是 5.0〜5.4 秒。
- 没有自动更新。想知道新版本，可以 Watch 这个仓库的 Releases。
- 有的碟不许跳过警告，也不许在警告期间打开菜单，这时 Enban 会提示。

## 自己编译

装了 Xcode 26 以上，或者只装它的 Command Line Tools，都能编译：

```sh
git clone https://github.com/MuneAkira6/enban.git && cd enban
sh scripts/setup-vlc.sh    # 下载 VLC 3.0.24，核对后取出 libVLC
sh scripts/build-app.sh    # 生成 build/Enban.app
```

代码怎么组织、没有碟怎么测试，写在 [CONTRIBUTING.md](CONTRIBUTING.md)（英文）里。报告问题用中文就行。

## 许可证

[GPL-3.0-or-later](LICENSE)。播放靠 [VideoLAN](https://www.videolan.org/) 项目的 libVLC 和 libbluray，见[第三方软件说明](Resources/Licenses/THIRD_PARTY_NOTICES.md)。Enban 与 VideoLAN、Macgo、Blu-ray Disc Association 都没有关系。
