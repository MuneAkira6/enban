import AppKit

/// 贴底两行的控制条。左组靠左，中组居中，右组靠右。
final class ControlBar: NSView {
    static let height: CGFloat = 77

    let topMenu = BarButton(.topMenu, "Top Menu", "F5", glow: 3, 1)
    let popupMenu = BarButton(.popupMenu, "Pop-up Menu", "F6", glow: 3, 1)
    let closeDisc = BarButton(.close, "Close This Disc", "⌘E", glow: 4, 0.7)
    let functions = BarButton(.functions, "Titles, Chapters, Audio, Subtitles", nil, glow: 4, 0.7)
    let play = BarButton(.play, "Play/Pause", "space", glow: 5, 0.67)
    let previous = BarButton(.previous, "Previous Chapter", "⌘←", glow: 4, 0.7)
    let next = BarButton(.next, "Next Chapter", "⌘→", glow: 4, 0.7)
    let volumeDown = BarButton(.quiet, nil, nil, glow: 3, 0.7)
    let volumeUp = BarButton(.loud, nil, nil, glow: 3, 0.7)
    let fullScreen = BarButton(.enterFullScreen, "Full Screen", "⌃⌘F", glow: 3, 1)
    let progress = ProgressBar()
    let volume = VolumeBar()

    private let time = NSTextField(labelWithString: "")
    private let shade = CAGradientLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        shade.colors = [0, 0.4].map { NSColor.black.withAlphaComponent($0).cgColor }
        shade.startPoint = CGPoint(x: 0, y: 1)
        shade.endPoint = CGPoint(x: 0, y: 0)
        layer?.addSublayer(shade)
        time.font = NSFont(name: "Menlo", size: 11)
        time.textColor = .white.withAlphaComponent(0.8)
        time.shadow = .outline
        time.wantsLayer = true
        [time, topMenu, popupMenu, closeDisc, functions, play, previous, next, volumeDown, volume, volumeUp, fullScreen, progress].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shade.frame = bounds
        CATransaction.commit()
        let w = bounds.width, row: CGFloat = 24
        func place(_ view: NSView, _ x: CGFloat, _ width: CGFloat = 28, _ height: CGFloat = 30) {
            view.frame = backingAlignedRect(NSRect(x: x - width / 2, y: row - height / 2, width: width, height: height), options: .alignAllEdgesNearest)
        }
        time.sizeToFit()
        time.setFrameOrigin(NSPoint(x: 19, y: row - time.frame.height / 2))
        place(topMenu, 253, 26)
        place(popupMenu, 279, 26)
        place(closeDisc, w / 2 - 93.5)
        place(functions, w / 2 - 50.5)
        place(play, w / 2, 40, 36)
        place(previous, w / 2 + 48.5)
        place(next, w / 2 + 82.5)
        place(volumeDown, w - 152, 24)
        volume.frame = NSRect(x: w - 137, y: row - 10, width: 59, height: 20)
        place(volumeUp, w - 62, 26)
        place(fullScreen, w - 29)
        let narrow = w < 838                                                              // 再窄就和中组挤在一起
        topMenu.isHidden = narrow
        popupMenu.isHidden = narrow
        progress.frame = NSRect(x: 12, y: 55 - ProgressBar.reach, width: w - 24, height: ProgressBar.reach * 2)
    }

    /// 空白处不收鼠标，让给画面（碟的菜单可能在下面）。
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self || hit === time ? nil : hit
    }

    /// 从音量条或音量加减键上开始的双指滑：往上、往右变大，滑 1 点变 1%，抬手就停。
    /// 鼠标滚轮没有「开始」，不会改音量。
    private var isSliding = false
    private var slid: CGFloat = 0

    override func scrollWheel(with event: NSEvent) {
        if event.phase.contains(.began) {
            let hit = superview.flatMap { hitTest($0.convert(event.locationInWindow, from: nil)) }
            isSliding = hit === volume || hit === volumeDown || hit === volumeUp
            slid = 0
        }
        guard isSliding, !event.phase.isEmpty else { return }
        // 按手指的方向算，和系统设置里的「自然滚动」开没开无关
        slid += (event.scrollingDeltaX - event.scrollingDeltaY) * (event.isDirectionInvertedFromDevice ? 1 : -1)
        let whole = slid.rounded(.towardZero)
        slid -= whole
        if whole != 0 { volume.onChange(volume.percent + Int(whole)) }
        if !event.phase.isDisjoint(with: [.ended, .cancelled]) { isSliding = false }
    }

    func update(_ state: PlayerState, volume percent: Int, muted: Bool) {
        let seekable = state.isSeekable
        progress.length = seekable ? state.length : 0
        progress.time = state.time
        switch state.phase {
        case .idle, .failed: time.stringValue = "0:00:00 / 0:00:00"
        default: time.stringValue = seekable ? "\(TimeText.string(state.time)) / \(TimeText.string(state.length))" : "-:--:-- / -:--:--"
        }
        play.icon = state.phase == .playing || state.phase == .opening ? .pause : .play
        volume.percent = percent
        volume.isMuted = muted
        volumeDown.icon = muted ? .muted : .quiet
        needsLayout = true
    }
}

/// 控制条的按钮：图标平时 80%，按下 100%，指针停上去时外面一圈白光。不接焦点，Tab 不会把空格抢走。
final class BarButton: NSButton {
    var icon: Icon { didSet { if icon != oldValue { updateImage() } } }
    private let glow: Float

    init(_ icon: Icon, _ name: String?, _ key: String?, glow radius: CGFloat, _ opacity: Float) {
        self.icon = icon
        glow = opacity
        super.init(frame: .zero)
        isBordered = false
        imagePosition = .imageOnly
        imageScaling = .scaleNone
        setButtonType(.momentaryChange)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.shadowColor = .white
        layer?.shadowOffset = .zero
        layer?.shadowRadius = radius
        layer?.shadowOpacity = 0
        if let name {
            toolTip = key.map { "\(tr(name))（\($0 == "space" ? tr("Space") : $0)）" } ?? tr(name)
            setAccessibilityLabel(tr(name))
        }
        updateImage()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func updateImage() {
        image = icon.image(opacity: 0.8)
        alternateImage = icon.image(opacity: 1)
    }

    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { layer?.shadowOpacity = glow }
    override func mouseExited(with event: NSEvent) { layer?.shadowOpacity = 0 }
}

/// 进度条和音量条共用的画法：半透明的线，圆钮直径 13，整个都在线的两端以内。
enum SliderTrack {
    static let knob: CGFloat = 13

    /// 圆钮中心的位置；fraction 是 0〜1。
    static func x(_ fraction: CGFloat, _ width: CGFloat) -> CGFloat { knob / 2 + (width - knob) * min(max(0, fraction), 1) }
    static func fraction(_ x: CGFloat, _ width: CGFloat) -> CGFloat { min(max(0, (x - knob / 2) / (width - knob)), 1) }

    /// pointer 是指针停着的位置：它到圆钮之间换一种灰。拖动时不给。
    static func draw(in bounds: NSRect, fraction: CGFloat, played: CGFloat = 0.5, pointer: CGFloat?, isDragging: Bool) {
        let y = bounds.midY, center = x(fraction, bounds.width), left = center - knob / 2, right = center + knob / 2
        NSGraphicsContext.saveGraphicsState()
        NSShadow.outline.set()
        let context = NSGraphicsContext.current?.cgContext
        context?.beginTransparencyLayer(auxiliaryInfo: nil)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: NSRect(x: 0, y: y - 1.5, width: bounds.width, height: 3), xRadius: 1.5, yRadius: 1.5).addClip()
        func line(_ from: CGFloat, _ to: CGFloat, _ color: NSColor) {
            guard to > from else { return }
            color.setFill()
            NSRect(x: from, y: y - 1.5, width: to - from, height: 3).fill()
        }
        let near = pointer.map { max(0, min($0, left)) } ?? left, far = pointer.map { min(bounds.width, max($0, right)) } ?? right
        line(0, near, NSColor(white: 1, alpha: played))
        line(near, left, NSColor(white: 0.75, alpha: 0.5))
        line(right, far, NSColor(white: 0.75, alpha: 0.5))
        line(far, bounds.width, NSColor(white: 0.5, alpha: 0.5))
        NSGraphicsContext.restoreGraphicsState()
        let circle = NSBezierPath(ovalIn: NSRect(x: left, y: y - knob / 2, width: knob, height: knob))
        let isOnKnob = pointer.map { abs($0 - center) <= knob / 2 } ?? false
        NSColor(white: 0.5, alpha: 0.3).setStroke()
        circle.stroke()
        NSGraphicsContext.current?.compositingOperation = .copy
        NSColor(white: 1, alpha: isDragging ? 1 : isOnKnob ? 0.88 : 0.7).setFill()
        circle.fill()
        context?.endTransparencyLayer()
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// 进度条。拖着只动圆钮，松手才跳；离开线太远松手就算取消。
final class ProgressBar: NSView {
    /// 线上下各多少算在条上。偏一点还算，偏多了就取消。
    static let reach: CGFloat = 10

    var onSeek: (Int64) -> Void = { _ in }
    var length: Int64 = 0 { didSet { if length != oldValue { needsDisplay = true } } }
    var time: Int64 = 0 { didSet { if time != oldValue { needsDisplay = true } } }
    private(set) var isDragging = false
    /// 指针指着的位置；nil 是没有指着。
    private var pointer: Int64? { didSet { showLabel(); needsDisplay = true } }
    private let label = TimeBubble()

    override init(frame: NSRect) {
        super.init(frame: frame)
        label.isHidden = true
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var clipsToBounds: Bool { get { false } set {} }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// 没有时间的时候（碟的菜单里）不收鼠标，让给画面。
    override func hitTest(_ point: NSPoint) -> NSView? { length > 0 && frame.contains(point) ? self : nil }

    override func draw(_ dirtyRect: NSRect) {
        let shown = isDragging ? pointer ?? time : time
        SliderTrack.draw(in: bounds, fraction: length > 0 ? CGFloat(shown) / CGFloat(length) : 0,
                   pointer: isDragging ? nil : pointer.map(position), isDragging: isDragging)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) { pointer = length > 0 ? value(at: event) : nil }
    override func mouseExited(with event: NSEvent) { if !isDragging { pointer = nil } }

    override func mouseDown(with event: NSEvent) {
        isDragging = true
        follow(event)
    }

    override func mouseDragged(with event: NSEvent) { follow(event) }

    override func mouseUp(with event: NSEvent) {
        let target = pointer
        isDragging = false
        if !isOnBar(event) { pointer = nil }
        needsDisplay = true
        if let target, isOnBar(event) {
            time = target                    // 先放到位，不等内核回话，免得圆钮弹回去一下
            onSeek(target)
        }
    }

    private func follow(_ event: NSEvent) {
        pointer = isOnBar(event) ? value(at: event) : nil
        needsDisplay = true
    }

    private func isOnBar(_ event: NSEvent) -> Bool { abs(convert(event.locationInWindow, from: nil).y - bounds.midY) <= Self.reach }

    private func value(at event: NSEvent) -> Int64 {
        Int64(CGFloat(length) * SliderTrack.fraction(convert(event.locationInWindow, from: nil).x, bounds.width))
    }

    private func position(of time: Int64) -> CGFloat { SliderTrack.x(CGFloat(time) / CGFloat(max(1, length)), bounds.width) }

    private func showLabel() {
        guard let pointer, length > 0 else { label.isHidden = true; return }
        label.text = TimeText.string(pointer)
        let x = position(of: pointer)
        label.setFrameOrigin(NSPoint(x: min(max(0, x - label.frame.width / 2), bounds.width - label.frame.width), y: bounds.midY + 12))
        label.isHidden = false
    }
}

/// 音量条。点哪里到哪里。
final class VolumeBar: NSView {
    var onChange: (Int) -> Void = { _ in }
    var percent = 100 { didSet { if percent != oldValue { needsDisplay = true } } }
    var isMuted = false { didSet { if isMuted != oldValue { needsDisplay = true } } }
    private var isDragging = false { didSet { needsDisplay = true } }
    private var pointer: CGFloat? { didSet { needsDisplay = true } }

    override var clipsToBounds: Bool { get { false } set {} }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        SliderTrack.draw(in: bounds, fraction: CGFloat(percent) / CGFloat(Player.maxVolume), played: isMuted ? 0.2 : 0.5,
                   pointer: isDragging ? nil : pointer, isDragging: isDragging)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) { pointer = convert(event.locationInWindow, from: nil).x }
    override func mouseExited(with event: NSEvent) { pointer = nil }
    override func mouseDown(with event: NSEvent) { isDragging = true; follow(event) }
    override func mouseDragged(with event: NSEvent) { follow(event) }
    override func mouseUp(with event: NSEvent) { isDragging = false }

    private func follow(_ event: NSEvent) {
        let x = convert(event.locationInWindow, from: nil).x
        pointer = x
        onChange(Int((SliderTrack.fraction(x, bounds.width) * CGFloat(Player.maxVolume)).rounded()))
    }
}

/// 进度条上方的时间。
final class TimeBubble: NSView {
    private let field = NSTextField(labelWithString: "")
    var text: String {
        get { field.stringValue }
        set {
            field.stringValue = newValue
            field.sizeToFit()
            setFrameSize(NSSize(width: field.frame.width + 10, height: field.frame.height + 4))
            field.setFrameOrigin(NSPoint(x: 5, y: 2))
        }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        field.font = NSFont(name: "Menlo", size: 11)
        field.textColor = NSColor(white: 0.9, alpha: 1)
        field.shadow = .text
        addSubview(field)
    }

    required init?(coder: NSCoder) { fatalError() }
}
