import AppKit

/// 盖在画面上收所有鼠标、键盘和拖放。鼠标转给 VLC 的子视图（碟的菜单靠它），按住拖就移动窗口。
final class InputView: NSView {
    weak var video: VideoView?
    var onKey: (Player.Key) -> Void = { _ in }
    var onDrop: (URL) -> Void = { _ in }
    var onMove: (NSPoint) -> Void = { _ in }
    var onExit: () -> Void = {}
    var onDoubleClick: () -> Void = {}
    /// ⇧＋拖移动画面，⇧＋双击回到正中。
    enum Pan { case begin, move(NSSize), center }
    var onPan: (Pan) -> Void = { _ in }
    private var pressed: NSEvent?
    private var panStart: NSPoint?
    private var pinch: Pinch?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        video?.vlcView?.mouseMoved(with: event)
        onMove(convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) { onExit() }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.shift) {
            panStart = event.clickCount == 2 ? nil : event.locationInWindow
            onPan(event.clickCount == 2 ? .center : .begin)
            return
        }
        panStart = nil
        pressed = event
        video?.vlcView?.mouseMoved(with: event)   // 直接点过来时，碟还不知道指针在哪
        video?.vlcView?.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = pressed else {
            if let from = panStart { onPan(.move(NSSize(width: event.locationInWindow.x - from.x, height: event.locationInWindow.y - from.y))) }
            return
        }
        let a = start.locationInWindow, b = event.locationInWindow
        guard hypot(b.x - a.x, b.y - a.y) > 4 else { return }
        pressed = nil
        window?.performDrag(with: start)
    }

    override func mouseUp(with event: NSEvent) {
        guard pressed != nil else { return }
        pressed = nil
        video?.vlcView?.mouseUp(with: event)
        if event.clickCount == 2 { onDoubleClick() }
    }

    /// 双指张开进全屏，收拢退出。按着 ⇧ 捏合是换缩放方式，还没做，不当成全屏。
    override func magnify(with event: NSEvent) {
        if event.phase.contains(.began) { pinch = event.modifierFlags.contains(.shift) ? nil : Pinch() }
        guard let window, pinch?.add(event.magnification, inFullScreen: window.styleMask.contains(.fullScreen)) == true else { return }
        window.toggleFullScreen(nil)
    }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .upArrow: onKey(.up)
        case .downArrow: onKey(.down)
        case .leftArrow: onKey(.left)
        case .rightArrow: onKey(.right)
        case .carriageReturn, .enter: onKey(.enter)
        default:
            if event.keyCode == 53 { if window?.styleMask.contains(.fullScreen) == true { window?.toggleFullScreen(nil) } }   // esc
            else { super.keyDown(with: event) }
        }
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { folder(in: sender) == nil ? [] : .copy }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard let url = folder(in: sender) else { return false }
        onDrop(url)
        return true
    }

    private func folder(in info: any NSDraggingInfo) -> URL? {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        return urls?.first
    }
}

/// 捏合：窗口里张开超过 0.25 进全屏，全屏里收拢超过 0.25 退出，触发一次后清零。
struct Pinch {
    private var amount = 0.0

    mutating func add(_ delta: Double, inFullScreen: Bool) -> Bool {
        amount += delta * (1 + amount)
        guard inFullScreen ? amount < -0.25 : amount > 0.25 else { return false }
        amount = 0
        return true
    }
}

enum PictureOffset {
    /// ⇧＋拖把画面挪到哪：只沿动得多的那个方向走，离正中不到 10 点就吸回正中。
    static func moved(from start: NSSize, by delta: NSSize) -> NSSize {
        var offset = start
        if abs(delta.width) >= abs(delta.height) { offset.width += delta.width } else { offset.height += delta.height }
        return hypot(offset.width, offset.height) < 10 ? .zero : offset
    }
}
