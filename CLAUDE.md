# enban（円盤）

macOS 蓝光播放器：放 BDMV 文件夹或 macOS 已挂载的 BD，碟上的菜单能用，颜色和 QuickTime 一致。给用户看的在 `README.md`，编译、测试和目录在 `CONTRIBUTING.md`。

- `docs/SPEC.md`：需求、已定的事、验收的正本。
- `docs/事实.md`：量过的事实。改播放、画面、插件之前先看；升级 VLC 或系统后重测。

## 规矩

- 照 Blu-ray Player Pro 的是布局、快捷键和行为，不用它的代码、图标、图片、文案和名称。颜色拿 QuickTime 当参照。
- 解密代码、密钥、证书、许可证不进仓库，也不进安装包。
- 不装 Xcode 也能编译：Command Line Tools 和 SwiftPM。
- 真碟的名字、本机路径不写进提交。
- 文档、注释、提交说明用简体中文；`README.md`、`CONTRIBUTING.md`、issue 模板、发版说明用英文。
- README 有英文、日文、简体、繁体四份，改一份要四份一起改。
