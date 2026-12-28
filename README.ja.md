# <img src="docs/images/icon.png" width="44" align="top" alt=""> Enban

[English](README.md) | 日本語 | [简体中文](README.zh-Hans.md) | [繁體中文](README.zh-Hant.md)

Enban は、ディスクのメニューがそのまま使える macOS 用の Blu-ray プレーヤーです。無料のオープンソースで、Apple シリコンでネイティブに動きます。ディスクをドライブに入れるか、BDMV フォルダのコピーを開くと、家のプレーヤーと同じようにオープニング、メニュー、本編の順に始まります。

![Enban で映像を再生している画面。下に再生バーと操作ボタンが並んでいる](docs/images/player.webp)

<sub>画面は *Big Buck Bunny* で作ったテスト用ディスク。© 2008 Blender Foundation, [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)</sub>

- メニューはマウスでも矢印キーでも操作できます。再生中のポップアップメニューも出ます。
- 色は QuickTime Player とほぼ同じ。テスト用の色で比べた差は、255段階のうち1まででした。Enban は VLC のエンジンを使っていますが、VLC 本体では同じ赤と緑がずっと派手に出ました（手元のディスプレイの場合）。
- シークしても画面がグレーになったり、ブロックノイズが出たりしません。0.1秒以内に続きが動き出します。
- インターレース解除は、必要な映像にだけかけます。手元にある 1080i のライブ BD は、大半が実際にはプログレッシブの映像でした。そこを素通しにして、再生にかかる電力は 6.4W から 0.65W に（M6 の Mac mini）。
- 前回の続きから再生できます。タイトルへの直接ジャンプを禁止しているディスクでも使えます。
- 表示は日本語・英語・簡体字中国語。

## Blu-ray Player Pro の代わりに

これまで Macgo の Blu-ray Player Pro を使っていました。もうメンテナンスされていないので、オープンソースの代替を作りました。2026年12月に確認した時点で公式サイトは消えていて、アプリは Intel 版しかありません。Intel アプリ全般を動かす Rosetta は [macOS 27 まで](https://developer.apple.com/documentation/apple-silicon/about-the-rosetta-translation-environment)です。

画面の配置、ショートカット、動作は Blu-ray Player Pro に合わせてあるので、使っていた人なら迷わないはずです。コードや画像は一切使っていません。

名前は「円盤」から。空飛ぶ円盤の円盤でもあります。

## インストール

Apple シリコンの Mac と macOS 14 以降が必要です。動作を確認したのは macOS 27 だけです。

1. [最新のリリース](https://github.com/MuneAkira6/enban/releases/latest)から `.dmg` をダウンロードして、Enban を「アプリケーション」に入れます。
2. 一度開きます。Apple の公証（有料の開発者アカウントが必要）を受けていないので、macOS に止められます。「システム設定」→「プライバシーとセキュリティ」で「このまま開く」を押してください（[Apple の説明](https://support.apple.com/ja-jp/guide/mac-help/mh40616/mac)）。

配布しているファイルは、このリポジトリから GitHub Actions がビルドしたものです。手元のファイルがそれかどうかは次のコマンドで確かめられます。

```sh
gh attestation verify Enban-*.dmg --repo MuneAkira6/enban
```

## 再生できるもの

| | |
|---|---|
| ドライブのディスク、フォルダのコピー | できます。`BDMV` が入っているフォルダか、`BDMV` そのものを選びます |
| ISO イメージ | 先に Finder でマウントしてください |
| 暗号化されたディスク | 自分で入れた MakeMKV などのライブラリを使います（[下の手順](#暗号化された-blu-ray-の再生方法)） |
| 映像 | H.264、MPEG-2、VC-1。テストはほとんど H.264 です |
| HDMV メニュー | 使えます |
| BD-J（Java）メニュー。洋画に多い | 使えません。メニューなしで、いちばん長いタイトルが始まります |
| 4K Ultra HD、Blu-ray 3D | 対象外 |

## 暗号化された Blu-ray の再生方法

市販のディスクはほとんど暗号化されています。Enban には復号の機能も鍵も入っていません。自分で入れたライブラリにディスクを渡す作りで、いちばん簡単なのは [MakeMKV](https://www.makemkv.com/) に付属しているものです。

1. MakeMKV を「アプリケーション」フォルダに入れます。ほかの場所にあると見つけられません。
2. MakeMKV を一度開いて、30日間の試用を始めるか、登録キーを入力します。
3. Enban を開いて、ディスクを入れます。設定は要りません。10秒ほどで自動的に始まります。

「保護バックエンドがこのディスクを開けませんでした。」と出たら、たいていは試用期間か登録キーの期限切れです。MakeMKV を開いて確認してください。どのライブラリを使っているかは設定（<kbd>⌘</kbd> <kbd>,</kbd>）でわかります。Homebrew の libaacs や、同じインターフェースを持つほかのライブラリも選べます。libaacs は鍵を自分で用意する必要があり、ドライブによっては証明書を拒否されます。

この方法で確認したのは、暗号化ディスク2枚で再生が始まるところまでです。うまくいったか、[Issues](https://github.com/MuneAkira6/enban/issues) で教えてください。この使い方が認められるかどうかは、お住まいの国や地域の法律によります。

## ショートカット

| | |
|---|---|
| メニューの移動、決定 | <kbd>←</kbd> <kbd>→</kbd> <kbd>↑</kbd> <kbd>↓</kbd>、<kbd>return</kbd> |
| トップメニュー、ポップアップメニュー | <kbd>F5</kbd>、<kbd>F6</kbd> |
| 再生／一時停止、停止 | <kbd>space</kbd>、<kbd>⌘</kbd> <kbd>.</kbd> |
| 前／次のチャプター | <kbd>⌘</kbd> <kbd>←</kbd>、<kbd>⌘</kbd> <kbd>→</kbd> |
| 5秒戻る／進む | <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>←</kbd>、<kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>→</kbd> |
| 音量、消音 | <kbd>⌘</kbd> <kbd>↑</kbd>、<kbd>⌘</kbd> <kbd>↓</kbd>、<kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>↓</kbd> |
| フルスクリーン、常に手前に表示 | <kbd>⌃</kbd> <kbd>⌘</kbd> <kbd>F</kbd>、<kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>T</kbd> |
| フォルダを開く、ディスクを開く | <kbd>⌘</kbd> <kbd>O</kbd>、<kbd>⌘</kbd> <kbd>D</kbd> |

## 知っておいてほしいこと

- Blu-ray は決まったフレームにしか飛べないので、5秒送りは実際には 5.0〜5.4 秒です。
- 自動アップデートはありません。新しい版は、このリポジトリの Watch でリリース通知を受け取ってください。
- 注意書きのスキップや、その間のメニュー操作を禁止しているディスクがあります。そのときは画面に出ます。

## 自分でビルドする

Xcode 26 以降か、その Command Line Tools だけでビルドできます。

```sh
git clone https://github.com/MuneAkira6/enban.git && cd enban
sh scripts/setup-vlc.sh    # VLC 3.0.24 をダウンロードして検証し、libVLC を取り出す
sh scripts/build-app.sh    # build/Enban.app ができる
```

コードの構成や、ディスクなしでテストする方法は [CONTRIBUTING.md](CONTRIBUTING.md)（英語）にあります。不具合の報告は日本語で大丈夫です。

## ライセンス

[GPL-3.0-or-later](LICENSE)。再生には [VideoLAN](https://www.videolan.org/) プロジェクトの libVLC と libbluray を使っています（[第三者ソフトウェアの一覧](Resources/Licenses/THIRD_PARTY_NOTICES.md)）。VideoLAN、Macgo、Blu-ray Disc Association とは関係ありません。
