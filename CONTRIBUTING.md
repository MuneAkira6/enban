# Contributing

Bug reports are the most useful thing you can send. I test with about 50 Japanese concert discs, so discs from elsewhere
are likely to find something new. English, Japanese and Chinese are all fine.

Report a security problem [privately](https://github.com/MuneAkira6/enban/security/advisories/new), not in an issue.

## Before you write code

Open an issue first for anything bigger than a fix. These will not be merged:

- decryption code, keys or certificates, or anything that downloads them
- code, icons or text taken from other players
- playback of ordinary video files, streaming, or an Intel version

## Building and testing

`sh scripts/setup-vlc.sh` once, then:

```sh
swift test                                  # unit tests, no disc needed
sh scripts/build-app.sh                     # build/Enban.app
python3 Tests/make_disc.py /tmp/disc        # writes a small test disc, needs ffmpeg
python3 Tests/accept.py v6 /tmp/disc        # acceptance tests on the real app, some need Pillow
```

`make_disc.py` can also make a disc that looks encrypted (`--encrypted`), one with a missing file (`--missing`) and one
with MPEG-2 video (`--mpeg2`). Each test in `accept.py` is a function with a description of what it needs. Your terminal needs the Screen
Recording and Accessibility permissions for them, and they use settings of their own, not yours.

To see what the app does, run it with a log: `open --env ENBAN_LOG=/tmp/enban.log -a build/Enban.app`.

## Where things are

| | |
|---|---|
| `Sources/Enban/Player.swift` | Everything that calls libVLC |
| `Sources/Enban/PlayerWindow.swift`, `ControlBar.swift`, `InputView.swift` | Window, controls, mouse and keyboard |
| `Sources/Enban/NativeProvider.swift`, `Protection.swift` | Recognising encrypted discs and finding the library for them |
| `plugin/psi_first.c` | VLC plugin that makes seeking clean |
| `plugin/deint_gate.c` | VLC plugin that decides when to deinterlace |
| `Tests/`, `tools/` | Tests, and the scripts that check seeking, sync, menus and deinterlacing on real discs |
| `docs/SPEC.md` | What the app should do, and the acceptance results |
| `docs/事实.md` | Measurements, and why the odd-looking parts of the code are there |

The two documents, the comments and the commit messages are in Chinese; keep comments in the files you touch in Chinese
if you can, and I will translate them if you cannot. User-visible text goes in all three `Localizable.strings`.

If you change seeking or decoding, run `tools/seek_check.py` on a disc: it compares every frame after a jump with what
ffmpeg decodes. If you change the engine options in `Player.swift`, read `docs/事实.md` first.

## Releasing

Set `VERSION` in `scripts/build-app.sh`, then push a tag such as `v0.1.0`. GitHub Actions builds the files and creates a
draft release. Download the draft's `.dmg`, run the acceptance tests on it, write the notes and publish.

Contributions are accepted under GPL-3.0-or-later.
