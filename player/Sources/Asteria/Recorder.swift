import AVFoundation
import AppKit

/// Films the app's own windows into an MP4, so it needs no screen recording
/// permission: the main one, and any menu, sheet or panel over it.
final class Recorder {
    private let view: NSView
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let size: CGSize
    private var timer: Timer?
    private var began = 0.0
    /// While set, no frames are taken; the time it lasted is cut out of the film.
    private var cutAt: Double?
    private var skipped = 0.0

    init(view: NSView, to url: URL) throws {
        // AVFoundation throws an Objective-C exception for a video with no height. Swift can't
        // catch that, and AppKit swallowing it mid-task leaves the app hung or crashing later.
        guard view.bounds.width > 0, view.bounds.height > 0 else { throw CocoaError(.fileWriteUnknown) }
        self.view = view
        size = CGSize(width: view.bounds.width * 2, height: view.bounds.height * 2)
        try? FileManager.default.removeItem(at: url)
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
            // Mostly still pictures: a low rate keeps a minute well under 12 MB.
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_000_000, AVVideoMaxKeyFrameIntervalKey: 60],
        ])
        input.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height,
        ])
        writer.add(input)
    }

    func start() {
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        began = CACurrentMediaTime()
        timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.capture() }
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    private func image() -> NSBitmapImageRep? { composed() ?? drawn() }

    private typealias Compose = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
    /// Swift hides this call because it's old, but it still works, and for an
    /// app's own windows macOS asks for no permission.
    private static let compose = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray")
        .map { unsafeBitCast($0, to: Compose.self) }

    /// What's on screen over the filmed view, from this app only. Its own
    /// windows are listed front to back.
    private func composed() -> NSBitmapImageRep? {
        guard let window = view.window, let compose = Self.compose, let top = NSScreen.screens.first?.frame.maxY else { return nil }
        let rect = window.convertToScreen(view.convert(view.bounds, to: nil))
        let ours = Set(NSApp.windows.filter(\.isVisible).map(\.windowNumber))
        var ids = (NSWindow.windowNumbers(options: []) ?? []).map(\.intValue).filter(ours.contains)
            .map { UnsafeRawPointer(bitPattern: $0) }
        guard !ids.isEmpty, let list = CFArrayCreate(nil, &ids, ids.count, nil),
            let image = compose(CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height), list, 1)?
                .takeRetainedValue()
        else { return nil }
        return NSBitmapImageRep(cgImage: image)
    }

    /// The view drawing itself, for when that fails.
    private func drawn() -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        rep.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    /// A cut: what happens until `resume` isn't filmed, and the film jumps over it.
    func cut() { cutAt = cutAt ?? CACurrentMediaTime() }

    func resume() {
        guard let cutAt else { return }
        skipped += CACurrentMediaTime() - cutAt
        self.cutAt = nil
    }

    private func capture() {
        guard cutAt == nil, input.isReadyForMoreMediaData, let pool = adaptor.pixelBufferPool, let frame = image()?.cgImage else { return }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        guard let buffer else { return }
        CVPixelBufferLockBaseAddress(buffer, [])
        let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        context?.setFillColor(Theme.base.cgColor)
        context?.fill(CGRect(origin: .zero, size: size))
        context?.draw(frame, in: CGRect(origin: .zero, size: size))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        adaptor.append(buffer, withPresentationTime: CMTime(seconds: CACurrentMediaTime() - began - skipped, preferredTimescale: 600))
    }

    func still(_ url: URL) {
        try? image()?.representation(using: .png, properties: [:])?.write(to: url)
    }

    func stop() async {
        timer?.invalidate()
        input.markAsFinished()
        await writer.finishWriting()
    }
}
