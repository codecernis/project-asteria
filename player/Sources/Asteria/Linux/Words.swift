import CGtk
import Foundation
import PlayerCore

struct Typeface: Equatable {
    var family = Theme.sans
    var size: Double
    var weight = 400
    /// Every digit as wide as the next, for numbers that change in place.
    var evenDigits = false
    /// No ligatures: one would fuse the anchor letter with its neighbour.
    var apart = false
    /// No kerning either: a word is then the sum of its letters.
    var plain = false
}

/// Text laid out by Pango, for drawing by hand.
final class Words {
    struct Run {
        var text: String
        var ink: Ink
        var behind: Ink?
    }

    let layout: OpaquePointer

    /// One for the app: glyphs may sit between whole pixels, or the anchor would jump by up to one from word to word.
    private static let context: OpaquePointer = {
        let context = pango_font_map_create_context(pango_cairo_font_map_get_default())!
        pango_context_set_round_glyph_positions(context, 0)
        let options = cairo_font_options_create()
        cairo_font_options_set_hint_style(options, CAIRO_HINT_STYLE_NONE)
        cairo_font_options_set_hint_metrics(options, CAIRO_HINT_METRICS_OFF)
        cairo_font_options_set_antialias(options, CAIRO_ANTIALIAS_GRAY)
        pango_cairo_context_set_font_options(context, options)
        cairo_font_options_destroy(options)
        pango_cairo_context_set_resolution(context, 96)
        return context
    }()

    init(_ runs: [Run], _ face: Typeface, width: Double? = nil, lines: Int? = nil, centred: Bool = false, spacing: Double = 0) {
        layout = pango_layout_new(Self.context)
        let font = pango_font_description_new()
        pango_font_description_set_family(font, face.family)
        pango_font_description_set_weight(font, PangoWeight(rawValue: PangoWeight.RawValue(face.weight)))
        pango_font_description_set_absolute_size(font, face.size * Double(PANGO_SCALE))
        pango_layout_set_font_description(layout, font)
        pango_font_description_free(font)
        pango_layout_set_text(layout, runs.map(\.text).joined(), -1)
        if let width { pango_layout_set_width(layout, Int32(max(width, 1) * Double(PANGO_SCALE))) }
        pango_layout_set_wrap(layout, PANGO_WRAP_WORD_CHAR)
        if let lines {
            pango_layout_set_ellipsize(layout, PANGO_ELLIPSIZE_END)
            pango_layout_set_height(layout, Int32(-lines))
        }
        if centred { pango_layout_set_alignment(layout, PANGO_ALIGN_CENTER) }
        pango_layout_set_spacing(layout, Int32(spacing * Double(PANGO_SCALE)))

        let list = pango_attr_list_new()
        pango_attr_list_insert(list, pango_attr_insert_hyphens_new(0))
        var features: [String] = []
        if face.evenDigits { features.append("tnum=1") }
        if face.apart || face.plain { features += ["liga=0", "clig=0", "dlig=0", "calt=0"] }
        if face.plain { features.append("kern=0") }
        if !features.isEmpty { pango_attr_list_insert(list, pango_attr_font_features_new(features.joined(separator: ", "))) }
        var at = 0
        for run in runs {
            let end = at + run.text.utf8.count
            func add(_ a: UnsafeMutablePointer<PangoAttribute>?) {
                guard let a else { return }
                a.pointee.start_index = guint(at)
                a.pointee.end_index = guint(end)
                pango_attr_list_insert(list, a)
            }
            func parts(_ ink: Ink) -> (guint16, guint16, guint16) {
                (guint16((ink.hex >> 16 & 0xFF) * 257), guint16((ink.hex >> 8 & 0xFF) * 257), guint16((ink.hex & 0xFF) * 257))
            }
            let (r, g, b) = parts(run.ink)
            add(pango_attr_foreground_new(r, g, b))
            if run.ink.alpha < 1 { add(pango_attr_foreground_alpha_new(guint16(max(run.ink.alpha, 0.001) * 65535))) }
            if let behind = run.behind {
                let (r, g, b) = parts(behind)
                add(pango_attr_background_new(r, g, b))
                add(pango_attr_background_alpha_new(guint16(max(behind.alpha, 0.001) * 65535)))
            }
            at = end
        }
        pango_layout_set_attributes(layout, list)
        pango_attr_list_unref(list)
    }

    convenience init(_ text: String, _ ink: Ink, _ face: Typeface, width: Double? = nil, lines: Int? = nil, centred: Bool = false, spacing: Double = 0) {
        self.init([Run(text: text, ink: ink)], face, width: width, lines: lines, centred: centred, spacing: spacing)
    }

    convenience init(_ text: AttributedString, _ face: Typeface, width: Double, spacing: Double) {
        let runs = text.runs.map { Run(text: String(text[$0.range].characters), ink: $0[InkKey.self] ?? Ink(\.text), behind: $0[BehindKey.self]) }
        self.init(runs, face, width: width, spacing: spacing)
    }

    isolated deinit { g_object_unref(layout.raw) }

    private func rect(_ r: PangoRectangle) -> CGRect {
        let s = Double(PANGO_SCALE)
        return CGRect(x: Double(r.x) / s, y: Double(r.y) / s, width: Double(r.width) / s, height: Double(r.height) / s)
    }
    /// The room the text takes, spaces and line heights included.
    var size: CGSize {
        var r = PangoRectangle()
        pango_layout_get_extents(layout, nil, &r)
        return rect(r).size
    }
    /// Where there's ink.
    var ink: CGRect {
        var r = PangoRectangle()
        pango_layout_get_extents(layout, &r, nil)
        return rect(r)
    }
    /// Nothing on this system has some of these letters, so a box is drawn.
    var isMissingLetters: Bool { pango_layout_get_unknown_glyphs_count(layout) > 0 }
    var baseline: Double { Double(pango_layout_get_baseline(layout)) / Double(PANGO_SCALE) }
    /// The left edge of the letter at a byte.
    func x(ofByte i: Int) -> Double {
        var r = PangoRectangle()
        pango_layout_index_to_pos(layout, Int32(i), &r)
        return Double(r.x) / Double(PANGO_SCALE)
    }

    /// Where some letters' own ink is, or nil if they have none.
    func ink(ofBytes range: Range<Int>) -> CGRect? {
        let at = pango_layout_get_iter(layout)
        defer { pango_layout_iter_free(at) }
        var out: CGRect?
        repeat {
            guard range.contains(Int(pango_layout_iter_get_index(at))) else { continue }
            var r = PangoRectangle()
            pango_layout_iter_get_cluster_extents(at, &r, nil)
            if r.width > 0 { out = out?.union(rect(r)) ?? rect(r) }
        } while pango_layout_iter_next_cluster(at) != 0
        return out
    }

    /// The middle of the letters' outline from side to side, or nil if they have none, as a colour picture hasn't.
    var outlineMiddle: Double? {
        let surface = cairo_recording_surface_create(CAIRO_CONTENT_ALPHA, nil)
        let cr = cairo_create(surface)!
        defer {
            cairo_destroy(cr)
            cairo_surface_destroy(surface)
        }
        cairo_set_tolerance(cr, 0.002)
        cairo_move_to(cr, 0, 0)
        pango_cairo_layout_path(cr, layout)
        var (left, top, right, bottom) = (0.0, 0.0, 0.0, 0.0)
        cairo_fill_extents(cr, &left, &top, &right, &bottom)
        return right > left ? (left + right) / 2 : nil
    }

    func draw(_ cr: OpaquePointer, _ x: Double, _ y: Double) {
        cairo_move_to(cr, x, y)
        // Not `pango_cairo_update_layout`: it would leave this drawing's scale behind for the next word's measurements,
        // and put its anchor off by a pixel after every word that had to shrink.
        pango_cairo_show_layout(cr, layout)
    }
}

// MARK: Shapes

func rounded(_ cr: OpaquePointer, _ r: CGRect, _ radius: Double) {
    cairo_new_sub_path(cr)
    cairo_arc(cr, r.maxX - radius, r.minY + radius, radius, -.pi / 2, 0)
    cairo_arc(cr, r.maxX - radius, r.maxY - radius, radius, 0, .pi / 2)
    cairo_arc(cr, r.minX + radius, r.maxY - radius, radius, .pi / 2, .pi)
    cairo_arc(cr, r.minX + radius, r.minY + radius, radius, .pi, .pi * 1.5)
    cairo_close_path(cr)
}

func paint(_ cr: OpaquePointer, _ ink: Ink, _ r: CGRect, radius: Double = 0) {
    ink.set(cr)
    if radius > 0 { rounded(cr, r, min(radius, r.height / 2, r.width / 2)) } else { cairo_rectangle(cr, r.minX, r.minY, r.width, r.height) }
    cairo_fill(cr)
}

/// A line just inside the edge.
func outline(_ cr: OpaquePointer, _ ink: Ink, _ r: CGRect, radius: Double, width: Double = 1) {
    ink.set(cr)
    cairo_set_line_width(cr, width)
    rounded(cr, r.insetBy(dx: width / 2, dy: width / 2), radius - width / 2)
    cairo_stroke(cr)
}

/// A thin bar, filled so far.
func bar(_ cr: OpaquePointer, _ fraction: Double, _ r: CGRect, _ ink: Ink) {
    cairo_save(cr)
    rounded(cr, r, r.height / 2)
    cairo_clip(cr)
    paint(cr, Ink(\.overlay, 0.35), r)
    paint(cr, ink, CGRect(x: r.minX, y: r.minY, width: r.width * min(max(fraction, 0), 1), height: r.height))
    cairo_restore(cr)
}

extension Ink {
    @MainActor init(_ themed: KeyPath<Theme.Type, Int>, _ alpha: Double) { self.init(Theme.self[keyPath: themed], alpha) }
}

/// Makes blank canvases blank: nothing drawn is nothing shown.
func erase(_ cr: OpaquePointer) {
    cairo_set_operator(cr, CAIRO_OPERATOR_CLEAR)
    cairo_paint(cr)
    cairo_set_operator(cr, CAIRO_OPERATOR_OVER)
}
