import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, NSMenuItemValidation {
    private let window = PlayerWindow()
    private var player: Player!
    private var functions: FunctionMenu!
    private var media: SystemMedia!
    private let positions = ResumeStore()
    private lazy var panel = NSOpenPanel()   // 建一个要 0.3 秒，不能算在启动里
    private var settings: SettingsWindow?
    private var disc: Disc?
    private var lastRecorded = Date.distantPast
    /// 启动时就要打开的文件夹：open 事件比窗口先到。
    private var pending: URL?
    private var volume = 100
    private var muted = false
    private var volumeObservers: [NSObjectProtocol] = []
    private let protectionProvider: any ProtectionProvider

    init(protectionProvider: any ProtectionProvider) {
        self.protectionProvider = protectionProvider
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let player = Player(view: window.video) else {
            alert("engine", tr("The playback engine could not start."), tr("Enban may be damaged. Reinstall it and try again."))
            NSApp.terminate(nil)
            return
        }
        self.player = player
        functions = FunctionMenu(player: player)
        NSApp.mainMenu = MainMenu.build(target: self, functions: functions)
        player.onChange = { [weak self] old, new in self?.changed(from: old, to: new) }
        player.onRefuse = { [weak self] in self?.refused($0) }
        player.onFailure = { [weak self] in self?.failed($0) }
        player.onVideoOutput = { [weak self] in self?.window.video.applyColorSpace() }
        media = SystemMedia(pause: { [weak self] in self?.pause($0) }, next: { [weak self] in self?.player.nextChapter() },
                            previous: { [weak self] in self?.player.previousChapter() }, seek: { [weak self] in self?.player.seek(to: $0) })
        connectWindow()
        watchMountedDiscs()
        if UserDefaults.standard.object(forKey: "volume") != nil { volume = min(UserDefaults.standard.integer(forKey: "volume"), Player.maxVolume) }
        player.setVolume(volume)
        refresh()
        window.makeKeyAndOrderFront(nil)
        if let url = pending {
            pending = nil
            open(url)
        } else {
            openMountedDiscIfNeeded()
        }
    }

    private func connectWindow() {
        window.delegate = self
        window.input.onKey = { [weak self] in self?.player.press($0) }
        window.input.onDrop = { [weak self] in self?.open($0) }
        window.input.onDoubleClick = { [weak self] in
            // 碟的菜单里，第一下已经点中了什么，不能再跳全屏
            guard let self, !player.state.inMenu, !player.state.isPopupOpen else { return }
            window.toggleFullScreen(nil)
        }
        let bar = window.bar
        bar.progress.onSeek = { [weak self] in self?.player.seek(to: $0) }
        bar.volume.onChange = { [weak self] in self?.setVolume($0) }
        for (button, action) in [
            (bar.topMenu, #selector(topMenu)), (bar.popupMenu, #selector(popupMenu)), (bar.closeDisc, #selector(closeDisc)),
            (bar.functions, #selector(showFunctions)), (bar.play, #selector(playPause)), (bar.previous, #selector(previousChapter)),
            (bar.next, #selector(nextChapter)), (bar.volumeDown, #selector(volumeDown)), (bar.volumeUp, #selector(volumeUp)),
            (bar.fullScreen, #selector(toggleFullScreen)),
        ] {
            button.target = self
            button.action = action
        }
    }

    private func changed(from old: PlayerState, to new: PlayerState) {
        window.update(new, volume: volume, muted: muted)
        window.title = new.phase == .idle ? "Enban" : new.discName ?? disc?.folderName ?? "Enban"
        window.isPopupOpen = new.isPopupOpen
        media.update(from: old, to: new, title: window.title)
        if !new.isActive { window.withdrawResume() }
        // 每 10 秒记一次，崩了也能接着看；离开正片时记下离开的地方
        if new.isSeekable, Date.now.timeIntervalSince(lastRecorded) > 10 { recordPosition(new) }
        else if old.isSeekable, !new.isSeekable || old.title != new.title { recordPosition(old) }
    }

    private func refresh() {
        Trace.write("volume \(volume) muted \(muted)")
        window.update(player.state, volume: volume, muted: muted)
    }

    private func refused(_ reason: Player.Refusal) {
        let message = switch reason {
        case .disc: tr("The disc does not allow this right now.")
        case .menu: tr("Not available in the disc menu.")
        case .paused: tr("Resume playback to open the pop-up menu.")
        case .noPopup: tr("There is no pop-up menu here.")
        case .resumeFromMenu: tr("Start playback from the disc menu to resume.")
        }
        window.show(message)
    }

    /// 和保护后端有关的提示多一个「打开设置」，缺什么、下一步做什么都写在那里。
    private func alert(_ kind: String, _ title: String, _ text: String, offersSettings: Bool = false) {
        Trace.write("alert \(kind)")
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        if offersSettings {
            alert.addButton(withTitle: tr("Open Settings"))
            alert.addButton(withTitle: tr("OK")).keyEquivalent = "\u{1b}"
        }
        let done = { [weak self] (response: NSApplication.ModalResponse) in
            if offersSettings, response == .alertFirstButtonReturn { self?.showSettings(nil) }
        }
        if window.isVisible, player != nil { alert.beginSheetModal(for: window, completionHandler: done) } else { done(alert.runModal()) }
    }

    // MARK: 打开

    /// 监听 Finder 已经挂载好的卷。真正插入后由系统先挂载，再发通知；不需要自己读 `/dev/disk*`。
    private func watchMountedDiscs() {
        let center = NSWorkspace.shared.notificationCenter
        volumeObservers.append(center.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] note in
            guard let self, let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL,
                  let disc = Disc(volume: url) else { return }
            Trace.diagnostic(component: "mount", path: url, returnStatus: "bdmv_found", failureStage: "mount")
            guard !self.player.state.isActive else {
                self.window.show(tr("A disc is ready to play."))
                return
            }
            self.open(disc)
        })
        volumeObservers.append(center.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] note in
            guard let self, let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            guard self.disc?.volumeURL?.standardizedFileURL == url.standardizedFileURL else { return }
            Trace.diagnostic(component: "mount", path: url, returnStatus: "removed", failureStage: "unmount")
            self.recordPosition(self.player.state)
            self.disc = nil
            self.functions.playlists = []
            self.window.withdrawResume()
            self.player.close()
            self.window.show(tr("The disc was removed."))
        })
    }

    /// 应用启动时如果已经有光盘，就像插入事件一样直接开始；多张时让用户选，避免猜错光驱。
    private func openMountedDiscIfNeeded() {
        guard !player.state.isActive else { return }
        let discs = DiscScanner.mountedDiscs()
        Trace.diagnostic(component: "mount", path: nil, returnStatus: discs.isEmpty ? "none" : "bdmv_found", failureStage: "scan")
        guard !discs.isEmpty else { return }
        chooseMountedDisc(discs)
    }

    private func chooseMountedDisc(_ discs: [Disc]) {
        guard !discs.isEmpty else {
            alert("noDisc", tr("No Blu-ray disc is mounted."), tr("Insert a disc and try again."))
            return
        }
        guard discs.count > 1 else {
            open(discs[0])
            return
        }
        let alert = NSAlert()
        alert.messageText = tr("Choose a disc to play")
        alert.informativeText = tr("More than one Blu-ray disc is mounted.")
        discs.enumerated().forEach { index, disc in
            alert.addButton(withTitle: disc.folderName.isEmpty ? tr("Disc %d", index + 1) : disc.folderName)
        }
        alert.addButton(withTitle: tr("Cancel"))
        Trace.diagnostic(component: "mount", path: nil, returnStatus: "selection_required", failureStage: "scan")
        alert.beginSheetModal(for: window) { [weak self] response in
            let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            guard let self, discs.indices.contains(index) else { return }
            self.open(discs[index])
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        if player == nil { pending = url } else { open(url) }
    }

    /// 检查要读盘，外置盘睡着时要等好几秒，所以不在主线程做。
    func open(_ url: URL) {
        DispatchQueue.global(qos: .userInitiated).async {
            switch Disc.inspect(folder: url) {
            case .disc(let disc):
                self.inspectAndOpen(disc)
            case .notDisc:
                Trace.diagnostic(component: "disc", path: url, returnStatus: "not_disc", failureStage: "structure_check")
                DispatchQueue.main.async { [self] in
                    alert("notDisc", tr("This folder is not a Blu-ray disc."), tr("Choose a folder that contains a BDMV folder, or the BDMV folder itself."))
                }
            case .structureCorrupted:
                Trace.diagnostic(component: "disc", path: url, returnStatus: "structure_corrupted", failureStage: "structure_check")
                DispatchQueue.main.async { [self] in present(.structureCorrupted) }
            }
        }
    }

    private func open(_ disc: Disc) {
        inspectAndOpen(disc)
    }

    private func inspectAndOpen(_ disc: Disc?) {
        DispatchQueue.global(qos: .userInitiated).async {
            let problem = disc?.check(using: self.protectionProvider)
            let identifier = disc?.identifier ?? ""
            let playlists = disc?.playlists ?? []
            DispatchQueue.main.async { [self] in open(disc, problem, identifier, playlists) }
        }
    }

    private func open(_ disc: Disc?, _ problem: Disc.Problem?, _ identifier: String, _ playlists: [Playlist]) {
        guard let disc else {
            alert("notDisc", tr("This folder is not a Blu-ray disc."), tr("Choose a folder that contains a BDMV folder, or the BDMV folder itself."))
            return
        }
        let openState = DiscOpenState(problem: problem)
        if case .blocked(let problem) = openState {
            present(problem)
            return
        }
        if disc == self.disc, player.state.isActive { Trace.write("same disc"); return }   // 正在放的就是它，不从头来
        recordPosition(player.state)
        self.disc = disc
        functions.playlists = playlists
        window.withdrawResume()
        player.open(disc, identifier: identifier, playlists: playlists)
        if case .readyWithMissingStreams(let files) = openState {
            present(.missingStreams(files))
        }
        if let last = positions.position(for: identifier) {
            window.offerResume(at: last.time) { [weak self] in self?.player.resume(title: last.title, time: last.time) }
        }
    }

    private func present(_ problem: Disc.Problem) {
        guard let prompt = PlaybackPromptCatalog.forProblem(problem) else { return }
        let detail = prompt.arguments.isEmpty
            ? tr(prompt.detailKey)
            : tr(prompt.detailKey, prompt.arguments.joined(separator: ", "))
        let isProtection = if case .protection = problem { true } else { false }
        alert(prompt.kind, tr(prompt.titleKey), detail, offersSettings: isProtection)
    }

    private func failed(_ reason: Player.FailureReason) {
        let prompt = PlaybackPromptCatalog.forFailure(reason)
        Trace.diagnostic(component: "player", path: disc?.root, returnStatus: reason.logValue, failureStage: "playback")
        alert(prompt.kind, tr(prompt.titleKey), tr(prompt.detailKey), offersSettings: reason.isProtection)
    }

    private func recordPosition(_ state: PlayerState) {
        guard state.isSeekable, !state.disc.isEmpty else { return }
        lastRecorded = .now
        positions.record(state.disc, title: state.title, time: state.time, length: state.length)
    }

    @objc func openFolder(_ sender: Any?) {
        if panel.isVisible { panel.makeKeyAndOrderFront(nil); return }
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = tr("Choose a folder that contains a BDMV folder, or the BDMV folder itself.")
        panel.begin { [weak self] response in
            if response == .OK, let url = self?.panel.url { self?.open(url) }
        }
    }

    @objc func openDisc(_ sender: Any?) {
        chooseMountedDisc(DiscScanner.mountedDiscs())
    }

    // MARK: 菜单命令

    @objc func showAbout(_ sender: Any?) {
        let credits = NSMutableAttributedString(string: tr("Free software under GPL-3.0-or-later. Uses libVLC from the VideoLAN project.") + "\n", attributes: [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor])
        if let licenses = Bundle.main.url(forResource: "Licenses", withExtension: nil) {
            credits.append(NSAttributedString(string: tr("Licenses"), attributes: [.font: NSFont.systemFont(ofSize: 11), .link: licenses]))
        }
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        credits.addAttribute(.paragraphStyle, value: center, range: NSRange(location: 0, length: credits.length))
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
        NSApp.activate()
    }

    @objc func showSettings(_ sender: Any?) {
        let settings = settings ?? SettingsWindow()
        self.settings = settings
        settings.level = window.level   // 主窗口浮在最前时，不能被它盖住
        settings.makeKeyAndOrderFront(sender)
    }

    /// 关掉的是主窗口。设置窗口还开着的话，app 不会跟着退出。
    func windowWillClose(_ notification: Notification) { settings?.close() }

    @objc func playPause(_ sender: Any?) {
        switch player.state.phase {
        case .idle, .failed: openFolder(sender)
        default: pause(nil)
        }
    }

    /// nil 是切换。停止后再放是从碟的开场开始。
    private func pause(_ paused: Bool?) {
        if player.state.phase == .stopped { if paused != true { player.restart() } } else { player.setPaused(paused) }
    }

    @objc func stop(_ sender: Any?) { player.stop() }
    @objc func closeDisc(_ sender: Any?) { player.close() }
    @objc func topMenu(_ sender: Any?) { player.topMenu() }
    @objc func popupMenu(_ sender: Any?) { player.togglePopup() }
    @objc func playFromBeginning(_ sender: Any?) { player.playFromBeginning() }
    @objc func previousChapter(_ sender: Any?) { player.previousChapter() }
    @objc func nextChapter(_ sender: Any?) { player.nextChapter() }
    @objc func skipBack(_ sender: Any?) { player.skip(-5000) }
    @objc func skipForward(_ sender: Any?) { player.skip(5000) }
    @objc func volumeUp(_ sender: Any?) { setVolume(volume + 10) }
    @objc func volumeDown(_ sender: Any?) { setVolume(volume - 10) }

    @objc func toggleFullScreen(_ sender: Any?) { window.toggleFullScreen(sender) }

    @objc func toggleMute(_ sender: Any?) {
        muted.toggle()
        player.setMuted(muted)
        refresh()
    }

    @objc func showFunctions(_ sender: NSView) {
        let menu = functions.panel()
        menu.delegate = self
        let corner = window.input.convert(NSPoint(x: sender.bounds.minX, y: 0), from: sender)
        menu.popUp(positioning: nil, at: NSPoint(x: corner.x, y: sender.frame.maxY + menu.size.height + 6), in: window.input)
    }

    func menuWillOpen(_ menu: NSMenu) { window.isMenuOpen = true }
    func menuDidClose(_ menu: NSMenu) { window.isMenuOpen = false }

    @objc func toggleFloat(_ sender: Any?) {
        window.level = window.level == .floating ? .normal : .floating
        Trace.write("float \(window.level == .floating)")
    }

    func windowDidEnterFullScreen(_ notification: Notification) { window.fullScreenChanged(); Trace.write("fullscreen true") }
    func windowDidExitFullScreen(_ notification: Notification) { window.fullScreenChanged(); Trace.write("fullscreen false") }

    private func setVolume(_ percent: Int) {
        volume = min(max(0, percent), Player.maxVolume)
        UserDefaults.standard.set(volume, forKey: "volume")
        if muted { toggleMute(nil) }   // 静音时调音量就解除静音
        player.setVolume(volume)
        refresh()
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let state = player?.state ?? PlayerState()
        switch item.action {
        case #selector(toggleMute): item.state = muted ? .on : .off; return true
        case #selector(toggleFloat): item.state = window.level == .floating ? .on : .off; return true
        case #selector(volumeUp), #selector(volumeDown), #selector(openFolder), #selector(openDisc), #selector(playPause),
             #selector(showAbout), #selector(showSettings): return true
        case #selector(closeDisc): return state.phase != .idle
        default: return state.isActive   // 现在做不了的（比如菜单里跳章）不变灰，按了给提示
        }
    }

    // MARK: 退出

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let player else { return .terminateNow }
        window.orderOut(nil)
        recordPosition(player.state)
        UserDefaults.standard.synchronize()
        player.shutdown { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}
