import AppKit

/// 给 VLC 画画面用的容器。VLC 会往里加自己的子视图。
final class VideoView: NSView {
    /// BT.709 原色＋gamma 1.961，交给 ColorSync 换算到显示器。QuickTime 就是这样解释视频的，
    /// VLC 自己只按显示器的原始颜色输出，偏艳。设在图层上，碟的菜单（曲名、光标）也一起换算。
    private static let videoColorSpace = CGColorSpace(
        calibratedRGBWhitePoint: [0.9505, 1, 1.0891], blackPoint: [0, 0, 0], gamma: [1.961, 1.961, 1.961],
        matrix: [0.4124, 0.2126, 0.0193, 0.3576, 0.7152, 0.1192, 0.1805, 0.0722, 0.9505])

    /// VLC 的子视图，鼠标事件转给它。
    var vlcView: NSView? { subviews.first { NSStringFromClass(type(of: $0)).contains("VLC") } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = .black
    }

    required init?(coder: NSCoder) { fatalError() }

    /// VLC 每次新开画面都会新建图层，每次都要重新设。
    func applyColorSpace() {
        guard !UserDefaults.standard.bool(forKey: "rawColor") else { return }   // 验收 V3 用：-rawColor YES
        guard let layer = openGLLayer(in: self) else { return }
        layer.colorspace = Self.videoColorSpace
        layer.setNeedsDisplay()
    }

    private func openGLLayer(in view: NSView) -> CAOpenGLLayer? {
        (view.layer as? CAOpenGLLayer) ?? view.subviews.lazy.compactMap { self.openGLLayer(in: $0) }.first
    }
}
