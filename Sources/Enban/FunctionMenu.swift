import AppKit

/// 功能菜单所需的最小播放器控制面。真实 Player 和测试播放器共用这份协议，
/// 菜单测试不需要启动 libVLC 或连接光盘。
protocol PlayerMenuControlling: AnyObject {
    var state: PlayerState { get }
    func setTitle(_ title: Int)
    func setChapter(_ chapter: Int)
    func setAudio(_ id: Int)
    func setSubtitle(_ id: Int)
}

/// 播放流程测试所需的完整控制面。真实 Player 和无 libVLC 的测试播放器都实现这份协议。
protocol PlaybackControlling: PlayerMenuControlling {
    var onChange: (_ old: PlayerState, _ new: PlayerState) -> Void { get set }
    func open(_ disc: Disc, identifier: String)
    func resume(title: Int, time: Int64)
}

extension Player: PlaybackControlling {}

/// 标题、章节、音轨、字幕四个子菜单。控制条的「功能」按钮和菜单栏都用它，每次打开时按当时的状态重填。
final class FunctionMenu: NSObject, NSMenuDelegate {
    enum Kind: Int { case titles, chapters, audio, subtitles }

    private unowned let player: any PlayerMenuControlling
    /// 当前这张碟的播放列表，音轨的编码和声道从这里查。
    var playlists: [Playlist] = []
    /// 隐藏字幕之前放的是哪条，再打开时回到它。
    private var hiddenSubtitle = -1

    init(player: any PlayerMenuControlling) { self.player = player }

    func item(_ kind: Kind) -> NSMenuItem {
        let title = [tr("Titles"), tr("Chapters"), tr("Audio Tracks"), tr("Subtitles")][kind.rawValue]
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        menu.delegate = self
        menu.autoenablesItems = false
        menu.identifier = NSUserInterfaceItemIdentifier(String(kind.rawValue))
        item.submenu = menu
        return item
    }

    func panel() -> NSMenu {
        let menu = NSMenu()
        menu.items = [item(.titles), item(.chapters), .separator(), item(.audio), item(.subtitles)]
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let kind = menu.identifier.flatMap({ Int($0.rawValue) }).flatMap(Kind.init) else { return }
        let state = player.state
        func add(_ title: String, _ detail: String = "", tag: Int, on: Bool, _ action: Selector) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.tag = tag
            item.state = on ? .on : .off
            item.representedObject = detail
            menu.addItem(item)
        }
        switch kind {
        case .titles where state.titles.count > 2:
            // 0 号是顶层菜单，最后一个是开场，菜单栏里另有命令
            for i in 1..<(state.titles.count - 1) where !state.titles[i].isMenu {
                let title = state.titles[i]
                add(title.name ?? tr("Title %d", i), title.length > 0 ? TimeText.string(title.length) : "", tag: i, on: i == state.title, #selector(chooseTitle))
            }
        case .chapters where state.isSeekable:
            for (i, start) in state.chapters.enumerated() {
                add(tr("Chapter %d", i + 1), TimeText.string(start), tag: i, on: i == state.chapter, #selector(chooseChapter))
            }
        case .audio where state.isActive:
            for (i, track) in state.audio.enumerated() {
                let format = playlist(length: state.length) { $0.audio[track.id] != nil }?.audio[track.id]
                add("\(i + 1)  \(Self.language(format?.language) ?? track.name)", format?.label ?? "", tag: track.id, on: track.id == state.audioID, #selector(chooseAudio))
            }
        case .subtitles where !state.subtitles.isEmpty:
            let isHidden = state.subtitleID < 0
            for (i, track) in state.subtitles.enumerated() {
                let language = playlist(length: state.length) { $0.subtitles[track.id] != nil }?.subtitles[track.id]
                add("\(i + 1)  \(Self.language(language) ?? track.name)", tag: track.id, on: track.id == state.subtitleID, #selector(chooseSubtitle))
                if isHidden, track.id == hiddenSubtitle { menu.items.last?.state = .mixed }
            }
            menu.addItem(.separator())
            add(tr("Hide Subtitles"), tag: 0, on: isHidden, #selector(toggleSubtitles))
        default: break
        }
        Self.align(menu.items)
        if menu.items.isEmpty {
            menu.addItem(withTitle: tr("None"), action: nil, keyEquivalent: "").isEnabled = false
        }
    }

    @objc private func chooseTitle(_ sender: NSMenuItem) { player.setTitle(sender.tag) }
    @objc private func chooseChapter(_ sender: NSMenuItem) { player.setChapter(sender.tag) }
    @objc private func chooseAudio(_ sender: NSMenuItem) { player.setAudio(sender.tag) }
    @objc private func chooseSubtitle(_ sender: NSMenuItem) { player.setSubtitle(sender.tag) }

    @objc private func toggleSubtitles(_ sender: NSMenuItem) {
        let state = player.state
        if state.subtitleID >= 0 {
            hiddenSubtitle = state.subtitleID
            player.setSubtitle(-1)
        } else if let track = state.subtitles.first(where: { $0.id == hiddenSubtitle }) ?? state.subtitles.first {
            player.setSubtitle(track.id)
        }
    }

    /// 右边那栏（时间、编码）按最长的一行对齐。
    private static func align(_ items: [NSMenuItem]) {
        let font = NSFont.menuFont(ofSize: 0)
        let widest = items.map { ($0.title as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        let style = NSMutableParagraphStyle()
        style.tabStops = [NSTextTab(textAlignment: .left, location: widest + 24)]
        for item in items {
            guard let detail = item.representedObject as? String, !detail.isEmpty else { continue }
            let text = NSMutableAttributedString(string: item.title, attributes: [.font: font, .paragraphStyle: style])
            text.append(NSAttributedString(string: "\t" + detail, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: font.pointSize, weight: .regular),
                .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: style]))
            item.attributedTitle = text
        }
    }

    private static func language(_ code: String?) -> String? {
        guard let code, !code.isEmpty, code != "und" else { return nil }
        return Locale.current.localizedString(forLanguageCode: code)
    }

    /// libVLC 不说在放哪个播放列表，用标题长度认。
    private func playlist(length: Int64, where hasTrack: (Playlist) -> Bool) -> Playlist? {
        playlists.first { abs($0.duration - length) < 50 && hasTrack($0) }
    }
}
