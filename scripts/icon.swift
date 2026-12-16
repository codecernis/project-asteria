// Draws the app icon: a word with its red anchor letter. Usage: swift icon.swift out.iconset
import AppKit

let out = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
}
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let px = points * scale
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    color(0x1E1E2E).setFill()
    NSBezierPath(roundedRect: NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8), xRadius: s * 0.18, yRadius: s * 0.18).fill()
    let base = NSFont.systemFont(ofSize: s * 0.34, weight: .semibold)
    let font = NSFont(descriptor: base.fontDescriptor.withDesign(.serif)!, size: s * 0.34)!
    let word = NSMutableAttributedString(string: "read", attributes: [.font: font, .foregroundColor: color(0xCDD6F4)])
    word.addAttribute(.foregroundColor, value: color(0xF38BA8), range: NSRange(location: 1, length: 1))
    let size = word.size()
    word.draw(at: NSPoint(x: (s - size.width) / 2, y: (s - size.height) / 2))
    color(0xF38BA8).setFill()
    let x = (s - size.width) / 2 + NSAttributedString(string: "r", attributes: [.font: font]).size().width
        + NSAttributedString(string: "e", attributes: [.font: font]).size().width / 2
    for y in [0.24, 0.70] { NSRect(x: x - s * 0.01, y: s * y, width: s * 0.02, height: s * 0.06).fill() }
    try rep.representation(using: .png, properties: [:])!
        .write(to: out.appending(path: "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
}
