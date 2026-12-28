// 画 app 图标：「円盤」的两个意思，光碟和飞碟。底下那束光是放映。
// 用法：swift scripts/make-icon.swift <输出.icns>（build-app.sh 会调）
// 高光、阴影不画，系统会加。底板是 1024 画布居中的 824 圆角方块：铺满或只画圆盘，系统会套一圈灰框。
import SwiftUI

func color(_ rgb: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
}

func draw(_ c: CGContext) {
    func fill(_ path: CGPath, _ rgb: Int) { c.addPath(path); c.setFillColor(color(rgb)); c.fillPath() }
    func circle(_ r: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r), transform: nil) }

    c.addPath(Path(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerRadius: 185.4, style: .continuous).cgPath)
    c.clip()
    let night = CGGradient(colorsSpace: nil, colors: [color(0x23306B), color(0x0D1230)] as CFArray, locations: nil)!
    c.drawLinearGradient(night, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])

    let beam = CGMutablePath()
    beam.addLines(between: [CGPoint(x: 430, y: 600), CGPoint(x: 594, y: 600), CGPoint(x: 760, y: 100), CGPoint(x: 264, y: 100)])
    fill(beam, 0xFFE27A)

    // 碟：原点放在碟心，压扁成斜着看的样子
    c.translateBy(x: 512, y: 610)
    c.scaleBy(x: 1, y: 0.4)
    let side = CGMutablePath()                                  // 厚度
    side.addRect(CGRect(x: -330, y: -72, width: 660, height: 72))
    fill(side, 0x8D97AC)
    c.translateBy(x: 0, y: -72); fill(circle(330), 0x8D97AC); c.translateBy(x: 0, y: 72)
    fill(circle(330), 0xE3E8F0)
    // 盘面的反光，左右两束对着，角度从正右方逆时针数
    let glints: [(CGFloat, CGFloat, Int)] = [
        (128, 144, 0x9A8CF0), (144, 161, 0x3FB4F5), (161, 178, 0x35D6A6), (178, 194, 0xFFD84A),
        (-52, -36, 0xFFD84A), (-36, -19, 0xFF9A4D), (-19, -2, 0xFF6F91), (-2, 14, 0xB98CF0)]
    for (from, to, rgb) in glints {
        let wedge = CGMutablePath()
        wedge.move(to: .zero)
        wedge.addArc(center: .zero, radius: 330, startAngle: from * .pi / 180, endAngle: to * .pi / 180, clockwise: false)
        fill(wedge, rgb)
    }
    fill(circle(120), 0xAEB6C4)
    fill(circle(104), 0xF3F5F9)
    fill(circle(60), 0x8D97AC)
}

let output = URL(fileURLWithPath: CommandLine.arguments[1])
let set = FileManager.default.temporaryDirectory.appendingPathComponent("enban-\(getpid()).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
// 不放 16、32 的：放了，1x 的屏幕上小图标会多一圈灰框（macOS 27.3 量的）；不放，系统从大图缩
for (points, scale) in [(128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let pixels = points * scale
    let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    draw(c)
    let png = NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
    try png.write(to: set.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
}
let iconutil = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"), arguments: ["-c", "icns", set.path, "-o", output.path])
iconutil.waitUntilExit()
try FileManager.default.removeItem(at: set)
exit(iconutil.terminationStatus)
