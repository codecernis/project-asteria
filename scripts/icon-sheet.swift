// Saves the icon's stills and a sheet of them for looking at, on light and dark.
// Usage: swift scripts/icon-sheet.swift dist/AppIcon.iconset proof/icon
import AppKit

let set = URL(filePath: CommandLine.arguments[1]), out = URL(filePath: CommandLine.arguments[2])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
var icons: [Int: CGImage] = [:]
for px in [16, 32, 128, 512] {
    let data = try Data(contentsOf: set.appending(path: "icon_\(px)x\(px).png"))
    try data.write(to: out.appending(path: "\(px).png"))
    icons[px] = NSBitmapImageRep(data: data)!.cgImage!
}
let (width, half) = (1100, 500)
let sheet = CGContext(
    data: nil, width: width, height: half * 2, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func draw(_ px: Int, x: Int, y: Int, size: Int, smooth: Bool = true) {
    sheet.interpolationQuality = smooth ? .high : .none
    sheet.draw(icons[px]!, in: CGRect(x: x, y: y, width: size, height: size))
}
for (shade, bottom) in [(0.96, half), (0.05, 0)] {
    sheet.setFillColor(CGColor(srgbRed: shade, green: shade, blue: shade, alpha: 1))
    sheet.fill(CGRect(x: 0, y: bottom, width: width, height: half))
    var x = 30
    for (px, size) in [(16, 16), (32, 32), (128, 128), (512, 256)] {
        draw(px, x: x, y: bottom + 230, size: size)
        x += size + 40
    }
    // Enlarged, pixel by pixel, to see what the small ones are made of.
    draw(16, x: 30, y: bottom + 10, size: 192, smooth: false)
    draw(32, x: 250, y: bottom + 10, size: 192, smooth: false)
    draw(512, x: 600, y: bottom + 10, size: 480)
}
try NSBitmapImageRep(cgImage: sheet.makeImage()!).representation(using: .png, properties: [:])!.write(to: out.appending(path: "sheet.png"))
