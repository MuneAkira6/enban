# Third-party software in Enban

Enban plays discs with libVLC from the VideoLAN project. Enban is not made or endorsed by VideoLAN.

The libraries below are unmodified copies from the official VLC 3.0.24 release for Apple silicon. They are separate files in `Contents/Frameworks` and `Contents/Resources/vlc/plugins`, so you can replace them with builds of your own. The licence texts are next to this file. The two plugins whose names start with `libenban_` are part of Enban (GPL-3.0-or-later).

| Component | Version | Licence | Source |
|---|---|---|---|
| libVLC, libvlccore and 28 plugins | 3.0.24 | LGPL-2.1-or-later | https://download.videolan.org/pub/videolan/vlc/3.0.24/vlc-3.0.24.tar.xz |
| `deinterlace` plugin (contains yadif) | 3.0.24 | GPL-2.0-or-later | same archive |
| FFmpeg | 8.1.2 | LGPL-2.1-or-later | https://ffmpeg.org/releases/ffmpeg-8.1.2.tar.xz |
| libbluray (includes libudfread) | 1.4.1 | LGPL-2.1-or-later | https://download.videolan.org/pub/videolan/libbluray/1.4.1/libbluray-1.4.1.tar.xz |
| libdvbpsi | 1.3.3 | LGPL-2.1-or-later | https://download.videolan.org/pub/videolan/libdvbpsi/1.3.3/libdvbpsi-1.3.3.tar.bz2 |
| SpeexDSP | 1.2.1 | BSD-3-Clause | https://downloads.xiph.org/releases/speex/speexdsp-1.2.1.tar.gz |
| FreeType | 2.14.3 | FreeType License | https://download.savannah.gnu.org/releases/freetype/freetype-2.14.3.tar.xz |
| libxml2 | 2.15.3 | MIT | https://download.gnome.org/sources/libxml2/2.15/libxml2-2.15.3.tar.xz |

The last six are linked into the plugins. VLC's patches for them are in `contrib/src/` of the VLC archive. All of these archives are also attached to each Enban release as `Enban-<version>-third-party-sources.tar`.

Portions of this software are copyright © The FreeType Project (https://freetype.org). All rights reserved.

Enban contains no decryption library, keys or certificates. A library that you choose in Settings is not part of Enban and has its own licence.
