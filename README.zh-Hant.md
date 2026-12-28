# <img src="docs/images/icon.png" width="44" align="top" alt=""> Enban

[English](README.md) | [日本語](README.ja.md) | [简体中文](README.zh-Hans.md) | 繁體中文

Enban 是免費開源的 macOS 藍光播放器，可以直接使用光碟內建的選單。把光碟放進光碟機，或是打開複製到硬碟上的 BDMV 檔案夾，它就會像家用藍光播放機一樣，從片頭、選單播到正片。原生支援 Apple 晶片。

![Enban 正在播放影片，視窗下方是進度列和控制按鈕](docs/images/player.webp)

<sub>畫面是用 *Big Buck Bunny* 製作的測試光碟，© 2008 Blender Foundation，[CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)</sub>

- 選單用滑鼠和方向鍵都能操作，播放中的彈出式選單也能用。
- 顏色和 QuickTime Player 一致：用測試色塊比較，255 階裡最多差 1 階。Enban 用的是 VLC 的核心，但在我的螢幕上，VLC 本身播放同樣的紅和綠要鮮豔得多。
- 跳轉後畫面不會閃灰或出現馬賽克，0.1 秒內就接著播放。
- 只在畫面需要時才去交錯。我手邊的 1080i 演唱會光碟，畫面大多其實是逐行的，不去動它，播放的耗電從 6.4 W 降到 0.65 W（M6 的 Mac mini）。
- 可以從上次停下的地方繼續看，光碟不允許直接跳到標題時也行。
- 介面有英文、日文和簡體中文，還沒有繁體中文。

## 取代 Blu-ray Player Pro

我以前用 Macgo 的 Blu-ray Player Pro 看光碟。它已經不再維護，所以我做了這個開源的替代品。2026 年 12 月我查看時，它的官網已經打不開；它又只有 Intel 版，而 Apple 表示能執行各種 Intel App 的 Rosetta [只提供到 macOS 27](https://developer.apple.com/documentation/apple-silicon/about-the-rosetta-translation-environment)。

Enban 的版面、快速鍵和操作方式都比照它，用慣的人可以直接上手。程式碼和圖片沒有使用它的。

名字來自日文的「円盤」，日本的影迷和樂迷用它稱呼 DVD 和藍光光碟，也是「空飛ぶ円盤」（飛碟）裡的那個詞。

## 安裝

需要 Apple 晶片的 Mac 和 macOS 14 以上版本。我只在 macOS 27 上測試過。

1. 從[最新版本](https://github.com/MuneAkira6/enban/releases/latest)下載 `.dmg`，把 Enban 拖進「應用程式」。
2. 打開一次。Enban 沒有經過 Apple 公證（需要付費的開發者帳號），所以 macOS 會擋下來。這時到「系統設定 → 隱私權與安全性」，按「強制打開」（[Apple 的說明](https://support.apple.com/zh-tw/guide/mac-help/mh40616/mac)）。香港的介面寫作「私隱與保安」和「強制開啟」。

安裝檔由 GitHub Actions 從這個儲存庫編譯。想確認手上的檔案是不是，可以執行：

```sh
gh attestation verify Enban-*.dmg --repo MuneAkira6/enban
```

## 可以播放什麼

| | |
|---|---|
| 光碟機裡的光碟、複製到硬碟上的檔案夾 | 可以。選擇包含 `BDMV` 的檔案夾，或是 `BDMV` 本身 |
| ISO 映像檔 | 先在 Finder 裡掛載 |
| 加密的光碟 | 要自己安裝 MakeMKV 或同類的函式庫，[做法見下](#加密的藍光光碟怎麼播放) |
| 視訊 | H.264、MPEG-2、VC-1。我測試的幾乎都是 H.264 |
| HDMV 選單 | 可以用 |
| BD-J（Java）選單，好萊塢電影裡很常見 | 不能用，會略過選單，直接播放最長的標題 |
| 4K Ultra HD、藍光 3D | 不支援 |

## 加密的藍光光碟怎麼播放

市面上賣的光碟大多有加密。Enban 不含解密程式碼，也不附金鑰，它把光碟交給你自己安裝的函式庫處理。最省事的是 [MakeMKV](https://www.makemkv.com/) 內附的那個：

1. 把 MakeMKV 裝進「應用程式」檔案夾，放在別處 Enban 找不到。
2. 打開一次 MakeMKV，開始 30 天試用，或是輸入註冊碼。
3. 打開 Enban，放入光碟。不用設定，大約 10 秒後自動開始播放。

如果 Enban 說保護後端打不開這張光碟，多半是試用期或註冊碼到期了，請打開 MakeMKV 看一下。設定（<kbd>⌘</kbd> <kbd>,</kbd>）裡會顯示目前用的是哪個函式庫，也可以換成 Homebrew 的 libaacs，或是介面相同的其他函式庫。libaacs 要自己準備金鑰，有些光碟機會拒絕它的憑證。

這個方法我只確認過兩張加密光碟能開始播放。你的光碟播得如何，歡迎到 [Issues](https://github.com/MuneAkira6/enban/issues) 告訴我。能不能這樣使用，要看你所在地的法律。

## 快速鍵

| | |
|---|---|
| 在選單裡移動、確認 | <kbd>←</kbd> <kbd>→</kbd> <kbd>↑</kbd> <kbd>↓</kbd>，<kbd>return</kbd> |
| 頂層選單、彈出式選單 | <kbd>F5</kbd>，<kbd>F6</kbd> |
| 播放／暫停、停止 | <kbd>空白鍵</kbd>，<kbd>⌘</kbd> <kbd>.</kbd> |
| 上一章、下一章 | <kbd>⌘</kbd> <kbd>←</kbd>，<kbd>⌘</kbd> <kbd>→</kbd> |
| 倒退、快轉 5 秒 | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>←</kbd>，<kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>→</kbd> |
| 音量、靜音 | <kbd>⌘</kbd> <kbd>↑</kbd>，<kbd>⌘</kbd> <kbd>↓</kbd>，<kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>↓</kbd> |
| 全螢幕、保持在最上層 | <kbd>⌃</kbd> <kbd>⌘</kbd> <kbd>F</kbd>，<kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>T</kbd> |
| 打開檔案夾、打開光碟 | <kbd>⌘</kbd> <kbd>O</kbd>，<kbd>⌘</kbd> <kbd>D</kbd> |

## 已知的限制

- 藍光只能跳到特定的影格，所以前後 5 秒實際是 5.0〜5.4 秒。
- 沒有自動更新。想知道新版本，可以 Watch 這個儲存庫的 Releases。
- 有的光碟不允許略過警告，也不允許在警告期間打開選單，這時 Enban 會提示。

## 自己編譯

裝了 Xcode 26 以上版本，或是只裝它的 Command Line Tools，都能編譯：

```sh
git clone https://github.com/MuneAkira6/enban.git && cd enban
sh scripts/setup-vlc.sh    # 下載 VLC 3.0.24，核對後取出 libVLC
sh scripts/build-app.sh    # 產生 build/Enban.app
```

程式碼的架構、沒有光碟時怎麼測試，寫在 [CONTRIBUTING.md](CONTRIBUTING.md)（英文）裡。回報問題用中文就可以。

## 授權

[GPL-3.0-or-later](LICENSE)。播放靠 [VideoLAN](https://www.videolan.org/) 專案的 libVLC 和 libbluray，見[第三方軟體說明](Resources/Licenses/THIRD_PARTY_NOTICES.md)。Enban 與 VideoLAN、Macgo、Blu-ray Disc Association 都沒有關係。
