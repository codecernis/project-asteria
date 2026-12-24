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
        var (w, h): (gint, gint) = (0, 0)
        // From the picture's first bytes, before any of it is unpacked.
        guard gdk_pixbuf_get_file_info(arguments[0], &w, &h) != nil, w > 0, h > 0, Int64(w) * Int64(h) <= most, min(w, h) >= smallest else { return 1 }
        let picture = max(w, h) > longest
            ? gdk_pixbuf_new_from_file_at_scale(arguments[0], longest, longest, 1, nil) : gdk_pixbuf_new_from_file(arguments[0], nil)
        // Turned the way its camera held it.
        guard let picture, let upright = gdk_pixbuf_apply_embedded_orientation(picture) else { return 1 }
        // A JPEG has no see-through parts: white shows there, as on paper.
        let (width, height) = (gdk_pixbuf_get_width(upright), gdk_pixbuf_get_height(upright))
        guard let flat = gdk_pixbuf_composite_color_simple(upright, width, height, GDK_INTERP_NEAREST, 255, 8, 0xFFFFFF, 0xFFFFFF) else { return 1 }
        return asteria_save_jpeg(flat, arguments[1]) != 0 ? 0 : 1
    }
}
