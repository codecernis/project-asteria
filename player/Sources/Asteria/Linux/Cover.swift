import CGtk
import Foundation

/// `asteria --cover IN OUT LONGEST SMALLEST MOST_PIXELS`: a picture made into a small JPEG, for the importer, which has no
/// decoder of its own. A process of its own, so a picture made to break the decoder takes nothing with it.
enum Cover {
    static func run(_ arguments: [String]) -> Int32 {
        guard arguments.count == 5, let longest = Int32(arguments[2]), let smallest = Int32(arguments[3]), let most = Int64(arguments[4]) else { return 2 }
        // Nothing here should need long, or much: whatever does is stopped.
        var cpu = rlimit(rlim_cur: 20, rlim_max: 20)
        setrlimit(__rlimit_resource_t(RLIMIT_CPU.rawValue), &cpu)
        // From the picture's first bytes, before any of it is unpacked.
        func fits(_ w: gint, _ h: gint) -> Bool { w > 0 && h > 0 && Int64(w) * Int64(h) <= most && min(w, h) >= smallest }
        var (w, h): (gint, gint) = (0, 0)
        let picture: OpaquePointer?
        if gdk_pixbuf_get_file_info(arguments[0], &w, &h) != nil {
            guard fits(w, h) else { return 1 }
            picture = max(w, h) > longest
                ? gdk_pixbuf_new_from_file_at_scale(arguments[0], longest, longest, 1, nil) : gdk_pixbuf_new_from_file(arguments[0], nil)
        } else {
            picture = webp(arguments[0], longest, fits)
        }
        // Turned the way its camera held it.
        guard let picture, let upright = gdk_pixbuf_apply_embedded_orientation(picture) else { return 1 }
        // A JPEG has no see-through parts: white shows there, as on paper.
        let (width, height) = (gdk_pixbuf_get_width(upright), gdk_pixbuf_get_height(upright))
        guard let flat = gdk_pixbuf_composite_color_simple(upright, width, height, GDK_INTERP_NEAREST, 255, 8, 0xFFFFFF, 0xFFFFFF) else { return 1 }
        return asteria_save_jpeg(flat, arguments[1]) != 0 ? 0 : 1
    }

    /// Many systems can't read WebP through GTK, but have the library: GTK's own needs bring it along. Opened only if a
    /// cover asks for it, so a system without it loses that cover and nothing else.
    private static func webp(_ path: String, _ longest: gint, _ fits: (gint, gint) -> Bool) -> OpaquePointer? {
        typealias Info = @convention(c) (UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<gint>?, UnsafeMutablePointer<gint>?) -> gint
        typealias Decode = @convention(c) (UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<gint>?, UnsafeMutablePointer<gint>?) -> UnsafeMutablePointer<UInt8>?
        guard let library = dlopen("libwebp.so.7", RTLD_NOW), let info = dlsym(library, "WebPGetInfo"), let decode = dlsym(library, "WebPDecodeRGBA"),
            let data = FileManager.default.contents(atPath: path)
        else { return nil }
        return data.withUnsafeBytes { bytes in
            let start = bytes.bindMemory(to: UInt8.self).baseAddress
            var (w, h): (gint, gint) = (0, 0)
            guard unsafeBitCast(info, to: Info.self)(start, bytes.count, &w, &h) != 0, fits(w, h),
                let pixels = unsafeBitCast(decode, to: Decode.self)(start, bytes.count, &w, &h),
                let whole = gdk_pixbuf_new_from_data(pixels, GDK_COLORSPACE_RGB, 1, 8, w, h, w * 4, nil, nil)
            else { return nil }
            let scale = min(Double(longest) / Double(max(w, h)), 1)
            return gdk_pixbuf_scale_simple(whole, max(gint(Double(w) * scale), 1), max(gint(Double(h) * scale), 1), GDK_INTERP_BILINEAR)
        }
    }
}
