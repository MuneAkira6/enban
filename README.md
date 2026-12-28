# <img src="docs/images/icon.png" width="44" align="top" alt=""> Enban

A Blu-ray player for macOS that shows the disc's own menus. Put a disc in the drive or open a copy of its BDMV folder,
and it starts the way it does on a standalone player: opening, menu, then whatever you choose.

![A film playing in Enban, with the control bar at the bottom of the window](docs/images/player.webp)

<sub>A test disc made from *Big Buck Bunny*, © 2008 Blender Foundation, [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)</sub>

*Enban* (円盤) is Japanese for *disc*. It is what fans there call a DVD or Blu-ray release, and also half of the word for
a flying saucer. I wrote it to replace Macgo's Blu-ray Player Pro, which has been discontinued. The layout and the
shortcuts follow that player; none of its code or artwork is used.

- **Menus work** with the mouse or the arrow keys, including pop-up menus over the film.
- **Colours match QuickTime Player.** On test patches the two differ by at most 1 of 255 levels.
- **Clean seeking.** No grey flashes or blocks after a jump, and playback goes on within a tenth of a second.
- **Deinterlacing only where the picture needs it.** Most 1080i concert discs hold progressive pictures. Leaving those
  alone cuts the power used for playback from 6.4 W to 0.65 W on my M6 Mac mini.
- **Picks up where you left off**, even on discs that do not allow jumping to a title.
- Native on Apple silicon, in English, Japanese and Simplified Chinese.

## Install

You need a Mac with Apple silicon and macOS 14 or later. I have only tested it on macOS 27.

1. Download the `.dmg` from the [latest release](https://github.com/MuneAkira6/enban/releases/latest) and drag Enban to
   Applications.
2. Open it once. macOS will block it, because Enban is not notarized: that needs a paid Apple developer account. Then go to
   **System Settings → Privacy & Security** and click **Open Anyway** ([Apple's instructions](https://support.apple.com/guide/mac-help/mh40616/mac)).

The releases are built from this repository by GitHub Actions. To check that yours is one of them:

```sh
gh attestation verify Enban-*.dmg --repo MuneAkira6/enban
```

## What it plays

| | |
|---|---|
| Disc in a drive, or a copy of its folder | Yes. Choose the folder that contains `BDMV`, or `BDMV` itself |
| ISO image | Mount it in Finder first |
| Encrypted disc | With a library that you install, see below |
| Video | H.264, MPEG-2 and VC-1. Nearly all my testing was with H.264 |
| HDMV menus | Yes |
| BD-J (Java) menus, common on Hollywood films | No. The longest title plays without the menu |
| 4K Ultra HD, Blu-ray 3D | Not supported |

### Encrypted discs

Most discs you can buy are encrypted. Enban contains no decryption code and no keys. It can hand the disc to a library
on your Mac that has the same interface as libaacs, and you choose which one in Settings (<kbd>⌘</kbd> <kbd>,</kbd>).

If [MakeMKV](https://www.makemkv.com/) is in your Applications folder, and registered or in its trial period, Enban uses
it without any setup. I have only checked that two encrypted discs start playing this way, so please
[tell me](https://github.com/MuneAkira6/enban/issues) how yours goes. Whether you may do this depends on the law where
you live.

## Shortcuts

| | |
|---|---|
| Move in a menu, choose | <kbd>←</kbd> <kbd>→</kbd> <kbd>↑</kbd> <kbd>↓</kbd>, <kbd>return</kbd> |
| Disc menu, pop-up menu | <kbd>F5</kbd>, <kbd>F6</kbd> |
| Play or pause, stop | <kbd>space</kbd>, <kbd>⌘</kbd> <kbd>.</kbd> |
| Previous or next chapter | <kbd>⌘</kbd> <kbd>←</kbd>, <kbd>⌘</kbd> <kbd>→</kbd> |
| Back or forward 5 seconds | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>←</kbd>, <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>→</kbd> |
| Volume, mute | <kbd>⌘</kbd> <kbd>↑</kbd>, <kbd>⌘</kbd> <kbd>↓</kbd>, <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>↓</kbd> |
| Full screen, float on top | <kbd>⌃</kbd> <kbd>⌘</kbd> <kbd>F</kbd>, <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>T</kbd> |
| Open a folder, open a disc | <kbd>⌘</kbd> <kbd>O</kbd>, <kbd>⌘</kbd> <kbd>D</kbd> |

## Known limits

- Blu-ray can only jump to certain frames, so 5 seconds is really 5.0 to 5.4.
- There is no automatic update. Watch this repository's releases to hear about new versions.
- Some discs forbid skipping the warnings or opening the menu during them. Enban tells you when the disc says no.

## Build it yourself

With Xcode 26 or later, or just its Command Line Tools:

```sh
git clone https://github.com/MuneAkira6/enban.git && cd enban
sh scripts/setup-vlc.sh    # downloads VLC 3.0.24, checks it and takes libVLC out of it
sh scripts/build-app.sh    # makes build/Enban.app
```

[CONTRIBUTING.md](CONTRIBUTING.md) explains how the code is laid out and how to test without owning a disc.

## Licence

[GPL-3.0-or-later](LICENSE). Playback is done by libVLC and libbluray from the
[VideoLAN](https://www.videolan.org/) project; see the
[third-party notices](Resources/Licenses/THIRD_PARTY_NOTICES.md). Enban is not affiliated with VideoLAN, Macgo or the
Blu-ray Disc Association.
