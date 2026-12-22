// Cuts the demo film down to the looping GIF in the README.
//   swift scripts/demo-gif.swift proof/demo/demo.mp4 docs/demo.gif
// The times are places in the film, so look at the result again if the film changes.
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

let cuts: [(from: Double, to: Double)] = [
    (1.0, 5.4),  // two books dragged in
    (7.0, 9.4),  // the library, the ring going along it
    (20.0, 21.8),  // a cover opening into its book
    (26.8, 28.9),  // m held: the page, and a click in it
    (29.9, 33.9),  // the chapter list, searched
    (39.0, 45.4),  // reading, into a status window and out, and back to the library
]
let step = 0.07  // GIF delays are whole hundredths of a second
let width = 900.0

guard CommandLine.arguments.count == 3 else { fatalError("usage: demo-gif.swift FILM GIF") }
let film = AVAssetImageGenerator(asset: AVURLAsset(url: URL(filePath: CommandLine.arguments[1])))
film.requestedTimeToleranceBefore = .zero
film.requestedTimeToleranceAfter = .zero
film.maximumSize = CGSize(width: width, height: width)

func pixels(_ image: CGImage) -> [UInt8] {
    var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let context = CGContext(
        data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return bytes
}

/// Video noise aside, is it the same picture? Then the last frame just stays up longer.
func same(_ a: [UInt8], _ b: [UInt8]) -> Bool {
    var changed = 0
    for i in a.indices where abs(Int(a[i]) - Int(b[i])) > 12 { changed += 1 }
    return changed < 40
}

var frames: [(image: CGImage, seconds: Double)] = []
var last: [UInt8] = []
for cut in cuts {
    for i in 0..<Int(((cut.to - cut.from) / step).rounded()) {
        let time = CMTime(seconds: cut.from + Double(i) * step, preferredTimescale: 600)
        let image = try await film.image(at: time).image
        let now = pixels(image)
        if !last.isEmpty, same(now, last) {
            frames[frames.count - 1].seconds += step
        } else {
            frames.append((image, step))
            last = now
        }
    }
}

let out = URL(filePath: CommandLine.arguments[2])
let gif = CGImageDestinationCreateWithURL(out as CFURL, UTType.gif.identifier as CFString, frames.count, nil)!
CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
for frame in frames {
    CGImageDestinationAddImage(gif, frame.image, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: frame.seconds]] as CFDictionary)
}
guard CGImageDestinationFinalize(gif) else { fatalError("couldn't write \(out.path)") }
let size = try FileManager.default.attributesOfItem(atPath: out.path)[.size] as! Int
print("\(frames.count) frames, \(String(format: "%.1f", frames.map(\.seconds).reduce(0, +))) s, \(size / 1000) KB")
