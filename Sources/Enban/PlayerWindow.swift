import AppKit

/// 主窗口：最下面是画面，上面盖一层收鼠标键盘的 `InputView`，控制条和提示在它上面。
/// 控制条和标题栏一起显隐：鼠标一动就出现，停 2 秒消失，停在条上不消失，离开窗口马上消失。
final class PlayerWindow: NSWindow {
    let video = VideoView(frame: NSRect(x: 0, y: 0, width: 1024, height: 576))
    let input: InputView
    let bar = ControlBar(frame: NSRect(x: 0, y: 0, width: 1024, height: ControlBar.height))
    private let notice = NoticeView()
    private let resume = ResumeButton()
    private static let idleColor = NSColor(white: 0.15, alpha: 1).cgColor
    /// ⇧＋拖把画面挪开了多少。
    private var pan = NSSize.zero
    private var panAtStart = NSSize.zero

    /// 功能菜单开着的时候不收起控制条。
    var isMenuOpen = false { didSet { if !isMenuOpen { showControls() } } }
    /// 碟的弹出菜单开着：控制条出来时画面缩到它上面，免得盖住菜单最下面一行。
    var isPopupOpen = false { didSet { if isPopupOpen != oldValue { layoutVideo(); if !isPopupOpen { showControls(moved: false) } } } }
    private var controlsVisible = false
    private var lastMove = 0.0
    private var idleTimer: Timer?
    /// 截图用：`-pinControls YES` 启动时控制条一直显示。
    private let isPinned = UserDefaults.standard.bool(forKey: "pinControls")

    init() {
        input = InputView(frame: video.frame)
        super.init(contentRect: video.frame, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        let root = NSView(frame: video.frame)
        root.wantsLayer = true
        root.layer?.backgroundColor = Self.idleColor
        for view in [video, input] {
            view.autoresizingMask = [.width, .height]
            root.addSubview(view)
        }
        input.video = video
        input.onMove = { [weak self] in self?.pointerMoved(at: $0) }
        input.onExit = { [weak self] in self?.pointerLeft() }
        input.onPan = { [weak self] in self?.movePicture($0) }
        bar.autoresizingMask = [.width, .maxYMargin]
        bar.alphaValue = 0
        bar.isHidden = true
        for view in [bar, notice, resume] as [NSView] { input.addSubview(view) }

        contentView = root
        title = "Enban"
        titlebarAppearsTransparent = true
        appearance = NSAppearance(named: .darkAqua)
        collectionBehavior = .fullScreenPrimary
        tabbingMode = .disallowed
        isReleasedWhenClosed = false
        contentMinSize = NSSize(width: 560, height: 109)
        center()
        setFrameAutosaveName("main")
        makeFirstResponder(input)
        NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: root, queue: nil) { [weak self] _ in self?.layoutOverlays() }
        root.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: self, queue: nil) { [weak self] _ in
            Trace.write("window visible \(self?.occlusionState.contains(.visible) ?? false)")
        }
        // 方向键、return、空格按住不放只算一下
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let single: Set<UInt16> = [123, 124, 125, 126, 36, 76, 49]
            let isHeld = event.isARepeat && event.window === self && !event.modifierFlags.contains(.command)
            return isHeld && single.contains(event.keyCode) ? nil : event
        }
        layoutOverlays()
        titlebar?.alphaValue = 0
        if isPinned { setControls(visible: true) }
    }

    func update(_ state: PlayerState, volume: Int, muted: Bool) {
        bar.update(state, volume: volume, muted: muted)
        titleVisibility = state.phase == .idle ? .hidden : .visible
        contentView?.layer?.backgroundColor = state.phase == .idle ? Self.idleColor : .black
        video.isHidden = state.phase == .idle
    }

    func show(_ message: String) { notice.show(message) }

    /// 「从 1:23:45 继续」，10 秒不点就消失。
    func offerResume(at time: Int64, action: @escaping () -> Void) { resume.offer(at: time, action: action); layoutOverlays() }
    func withdrawResume() { resume.isHidden = true }

    // MARK: 显隐

    private var titlebar: NSView? { standardWindowButton(.closeButton)?.superview?.superview }
    private var isFullScreen: Bool { styleMask.contains(.fullScreen) }

    private func pointerMoved(at point: NSPoint) {
        if isFullScreen, point.y >= input.bounds.height - 1 { setControls(visible: false); return }   // 碰顶边：系统的菜单栏出来，控制条让开
        lastMove = ProcessInfo.processInfo.systemUptime
        showControls()
    }

    private func showControls(moved: Bool = true) {
        if moved { setControls(visible: true) }
        idleTimer?.invalidate()
        idleTimer = .scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in self?.idle() }
    }

    private func idle() {
        guard !isMenuOpen, !bar.progress.isDragging, !isPopupOpen else { return }
        let point = input.convert(mouseLocationOutsideOfEventStream, from: nil)
        let inside = input.bounds.contains(point)
        // 停在控制条或标题栏上就不收；离开它们一定会再动鼠标，到时重新计时
        if inside, bar.frame.contains(point) || (!isFullScreen && point.y > contentLayoutRect.maxY) { return }
        setControls(visible: false)
        if inside, isKeyWindow { NSCursor.setHiddenUntilMouseMoves(true) }
    }

    private func pointerLeft() {
        guard !isMenuOpen, !bar.progress.isDragging, !isPopupOpen else { return }
        idleTimer?.invalidate()
        setControls(visible: false)
    }

    private func setControls(visible: Bool) {
        guard visible != controlsVisible, visible || !isPinned else { return }
        controlsVisible = visible
        Trace.write("controls \(visible ? "show" : "hide") \(String(format: "%.3f", ProcessInfo.processInfo.systemUptime - lastMove)) after move")
        if visible { bar.isHidden = false }
        layoutVideo()
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            bar.animator().alphaValue = visible ? 1 : 0
            titlebar?.animator().alphaValue = visible || isFullScreen ? 1 : 0
        }, completionHandler: { [self] in if !controlsVisible { bar.isHidden = true } })
    }

    /// 全屏时标题栏归系统管，要一直是不透明的；退出后再跟着控制条走。画面挪开了的回到正中。
    func fullScreenChanged() {
        titlebar?.alphaValue = controlsVisible || isFullScreen ? 1 : 0
        bar.fullScreen.icon = isFullScreen ? .exitFullScreen : .enterFullScreen
        pan = .zero
        layoutVideo()
    }

    // MARK: 位置

    private var videoFrame: NSRect {
        guard let root = contentView else { return .zero }
        var frame = root.bounds
        if isPopupOpen, controlsVisible {
            frame.origin.y = ControlBar.height
            frame.size.height -= ControlBar.height
        }
        return frame.offsetBy(dx: pan.width, dy: pan.height)
    }

    private func layoutVideo() {
        let frame = videoFrame
        if video.frame != frame { video.frame = frame }
    }

    private func movePicture(_ step: InputView.Pan) {
        switch step {
        case .begin: panAtStart = pan
        case .move(let delta):
            let old = pan
            pan = PictureOffset.moved(from: panAtStart, by: delta)
            if pan == .zero, old != .zero { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            layoutVideo()
        case .center:
            pan = .zero
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                video.animator().frame = videoFrame
            }
        }
        Trace.write("pan \(Int(pan.width)) \(Int(pan.height))")
    }

    private func layoutOverlays() {
        layoutVideo()
        resume.setFrameOrigin(NSPoint(x: input.bounds.width - resume.frame.width - 16, y: ControlBar.height + 12))
        notice.topRight = NSPoint(x: input.bounds.width - 48, y: input.bounds.height - 30)
    }
}

/// 右上角的一行提示，停 2.2 秒，直接出现直接消失。
final class NoticeView: NSView {
    private let field = NSTextField(labelWithString: "")
    private var timer: Timer?
    var topRight = NSPoint.zero { didSet { place() } }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        field.font = .systemFont(ofSize: 22, weight: .medium)
        field.textColor = NSColor(white: 0.9, alpha: 1)
        field.shadow = .text
        addSubview(field)
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ message: String) {
        field.stringValue = message
        field.sizeToFit()
        setFrameSize(field.frame.size)
        place()
        isHidden = false
        Trace.write("notice show \(message)")
        timer?.invalidate()
        timer = .scheduledTimer(withTimeInterval: 2.2, repeats: false) { [weak self] _ in
            self?.isHidden = true
            Trace.write("notice hide")
        }
    }

    private func place() { setFrameOrigin(NSPoint(x: topRight.x - frame.width, y: topRight.y - frame.height)) }
}

/// 「从 1:23:45 继续」的按钮，在控制条右上方。
final class ResumeButton: NSButton {
    private var run: () -> Void = {}
    private var timer: Timer?

    init() {
        super.init(frame: .zero)
        isBordered = false
        wantsLayer = true
        shadow = .text
        target = self
        action = #selector(pressed)
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func offer(at time: Int64, action: @escaping () -> Void) {
        run = action
        attributedTitle = NSAttributedString(string: "▶\u{FE0E} " + tr("Resume from %@", TimeText.string(time)), attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor(white: 0.9, alpha: 1)])
        let size = intrinsicContentSize
        setFrameSize(NSSize(width: size.width + 24, height: size.height + 14))
        isHidden = false
        Trace.write("resume offered \(time)")
        timer?.invalidate()
        timer = .scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in self?.isHidden = true }
    }

    @objc private func pressed() {
        isHidden = true
        run()
    }
}
