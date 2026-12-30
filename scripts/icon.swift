// Draws the app icon: one falling star, head in the anchor red, trail dissolving to the upper right.
// Usage: swift icon.swift out.iconset [RRGGBB]    another accent than the red, to tell a second build apart
import AppKit

let out = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
let red = CommandLine.arguments.count > 2 ? Int(CommandLine.arguments[2], radix: 16)! : 0xF38BA8
func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }

/// A five-pointed star with one point aimed at `facing` (radians): the way it falls.
func star(at c: CGPoint, radius r: CGFloat, inner: CGFloat, facing: CGFloat) -> NSBezierPath {
    let path = NSBezierPath()
    for i in 0..<10 {
        let a = facing + CGFloat(i) * .pi / 5, d = i % 2 == 0 ? r : r * inner
        let p = CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d)
        if i == 0 { path.move(to: p) } else { path.line(to: p) }
    }
    path.close()
    path.lineJoinStyle = .round
    return path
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

    // Small sizes are bolder and simpler: a fat head and a short, wide trail.
    let bold: CGFloat = px <= 32 ? 1 : px <= 64 ? 0.5 : 0
    let head = CGPoint(x: s * 0.355, y: s * 0.35)
    let radius = s * mix(0.12, 0.17, bold)
    let length = s * mix(0.56, 0.44, bold)
    let width = s * mix(0.068, 0.1, bold)
    let bow: CGFloat = 0.12
    let u = CGPoint(x: 0.7071, y: 0.7071), n = CGPoint(x: -0.7071, y: 0.7071)
    func at(_ along: CGFloat, _ across: CGFloat) -> CGPoint {
        // The centreline bows a little, the way a fall bends.
        let bent = across - bow * length * pow(along / length, 2)
        return CGPoint(x: head.x + u.x * along + n.x * bent, y: head.y + u.y * along + n.y * bent)
    }

    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8), xRadius: s * 0.18, yRadius: s * 0.18).addClip()

    // Soft glow under the head.
    NSGraphicsContext.saveGraphicsState()
    let glow = NSGradient(colorsAndLocations: (color(red, 0.34), 0), (color(red, 0.10), 0.5), (color(red, 0), 1))!
    glow.draw(fromCenter: head, radius: 0, toCenter: head, radius: radius * 2.4, options: [])
    NSGraphicsContext.restoreGraphicsState()

    // The trail is a run of soft dots that shrink and fade along a bowed line, so it has no edge
    // to see: brightest at the head, gone before the end.
    // Few dots at small sizes: hundreds of faint ones would only add rounding noise.
    let steps = px <= 64 ? 36 : 220
    for k in 0..<steps {
        let f = CGFloat(k) / CGFloat(steps)
        let r = width * pow(1 - f, 0.8) + s * 0.004
        let a = mix(0.085, 0.05, bold) * 220 / CGFloat(steps) * pow(1 - f, 1.7)
        let dot = NSGradient(colorsAndLocations: (color(red, a), 0), (color(red, a * 0.6), 0.5), (color(red, 0), 1))!
        dot.draw(fromCenter: at(f * length, 0), radius: 0, toCenter: at(f * length, 0), radius: r, options: [])
    }
    NSGraphicsContext.restoreGraphicsState()

    color(red).setFill()
    color(red).setStroke()
    let shape = star(at: head, radius: radius, inner: mix(0.37, 0.46, bold), facing: .pi * 1.25)
    shape.lineWidth = s * 0.005
    shape.fill()
    shape.stroke()

    try rep.representation(using: .png, properties: [:])!
        .write(to: out.appending(path: "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
}
