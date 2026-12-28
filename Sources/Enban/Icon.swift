import AppKit

/// 控制条的图标：直角的几何形，按点数画，白色。
enum Icon {
    case play, pause, previous, next, functions, close, topMenu, popupMenu, quiet, loud, muted, enterFullScreen, exitFullScreen

    var size: NSSize {
        switch self {
        case .play, .pause: NSSize(width: 21, height: 23)
        case .previous, .next: NSSize(width: 13, height: 15)
        case .functions, .close: NSSize(width: 15, height: 15)
        case .topMenu: NSSize(width: 12, height: 10.5)
        case .popupMenu: NSSize(width: 13, height: 10.5)
        case .quiet: NSSize(width: 11.5, height: 14)
        case .muted: NSSize(width: 14, height: 14)
        case .loud: NSSize(width: 17.5, height: 14)
        case .enterFullScreen: NSSize(width: 16, height: 16)
        case .exitFullScreen: NSSize(width: 18, height: 18)
        }
    }

    /// 四周留给黑影的边。
    private static let margin: CGFloat = 4

    func image(opacity: CGFloat) -> NSImage {
        let size = size, margin = Self.margin
        return NSImage(size: NSSize(width: size.width + margin * 2, height: size.height + margin * 2), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.translateBy(x: margin, y: margin)
            NSShadow.outline.set()
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            NSColor.white.withAlphaComponent(opacity).set()
            draw(size.width, size.height)
            context.endTransparencyLayer()
            return true
        }
    }

    private func draw(_ w: CGFloat, _ h: CGFloat) {
        func bar(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) { NSBezierPath(rect: NSRect(x: x, y: y, width: width, height: height)).fill() }
        func shape(_ points: (CGFloat, CGFloat)...) {
            let path = NSBezierPath()
            path.move(to: NSPoint(x: points[0].0, y: points[0].1))
            points.dropFirst().forEach { path.line(to: NSPoint(x: $0.0, y: $0.1)) }
            path.close()
            path.fill()
        }
        func speaker() { shape((0, 4), (3, 4), (7.5, 0.5), (7.5, 13.5), (3, 10), (0, 10)) }
        func wave(_ radius: CGFloat) {
            let path = NSBezierPath()
            path.appendArc(withCenter: NSPoint(x: 6.5, y: 7), radius: radius, startAngle: -40, endAngle: 40)
            path.lineWidth = 1.4
            path.stroke()
        }
        /// 从 a 到 b 的线，b 那头是箭头。
        func arrow(from a: NSPoint, to b: NSPoint, head: CGFloat) {
            let path = NSBezierPath(), dx: CGFloat = b.x > a.x ? -1 : 1, dy: CGFloat = b.y > a.y ? -1 : 1
            path.move(to: a); path.line(to: b)
            path.move(to: NSPoint(x: b.x + dx * head, y: b.y)); path.line(to: b); path.line(to: NSPoint(x: b.x, y: b.y + dy * head))
            path.lineWidth = 1.4
            path.stroke()
        }
        switch self {
        case .play: shape((0, 0), (w, h / 2), (0, h))
        case .pause: bar(1, 0, 6.5, h); bar(w - 7.5, 0, 6.5, h)
        case .previous: bar(0, 0, 2, h); shape((w, 0), (w, h), (2, h / 2))
        case .next: bar(w - 2, 0, 2, h); shape((0, 0), (0, h), (w - 2, h / 2))
        case .functions: for y in [0, 6, 12] as [CGFloat] { bar(0, y, w, 3) }
        case .close: bar(0, 0, w, 3); shape((0, 6), (w, 6), (w / 2, h))
        case .topMenu: for y in [0, 4.25, 8.5] as [CGFloat] { bar(0, y, 2, 2); bar(4, y, w - 4, 2) }
        case .popupMenu: for x in [0, 7.25] as [CGFloat] { for y in [0, 6] as [CGFloat] { bar(x, y, 5.75, 4.5) } }
        case .quiet: speaker(); wave(4)
        case .loud: speaker(); wave(4); wave(7); wave(10)
        case .muted:
            speaker()
            let cross = NSBezierPath()
            cross.move(to: NSPoint(x: 9.2, y: 4.6)); cross.line(to: NSPoint(x: 14, y: 9.4))
            cross.move(to: NSPoint(x: 9.2, y: 9.4)); cross.line(to: NSPoint(x: 14, y: 4.6))
            cross.lineWidth = 1.4
            cross.stroke()
        case .enterFullScreen:
            arrow(from: NSPoint(x: w / 2 + 1.2, y: h / 2 + 1.2), to: NSPoint(x: w - 0.7, y: h - 0.7), head: 5)
            arrow(from: NSPoint(x: w / 2 - 1.2, y: h / 2 - 1.2), to: NSPoint(x: 0.7, y: 0.7), head: 5)
        case .exitFullScreen:
            arrow(from: NSPoint(x: w - 0.7, y: h - 0.7), to: NSPoint(x: w / 2 + 1.7, y: h / 2 + 1.7), head: 5)
            arrow(from: NSPoint(x: 0.7, y: 0.7), to: NSPoint(x: w / 2 - 1.7, y: h / 2 - 1.7), head: 5)
        }
    }
}

extension NSShadow {
    private static func black(_ opacity: CGFloat, blur: CGFloat) -> NSShadow {
        let shadow = NSShadow()
        shadow.shadowColor = .black.withAlphaComponent(opacity)
        shadow.shadowBlurRadius = blur
        return shadow
    }

    /// 控制条上白色的东西都带一圈淡黑影。深色画面上看不出来，碟的菜单是白底时靠它托出轮廓。
    static let outline = black(0.7, blur: 2.5)
    /// 直接写在画面上的字。
    static let text = black(1, blur: 6)
}
