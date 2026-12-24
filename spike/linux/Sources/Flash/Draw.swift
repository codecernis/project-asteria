import CGtk
import Foundation
import PlayerCore

let palette = Palette.named(.mocha)
let fontFamily = "Literata, New York, Noto Serif, DejaVu Serif, Serif"

func ink(_ cr: OpaquePointer, _ hex: Int) {
    cairo_set_source_rgb(cr, Double(hex >> 16 & 0xFF) / 255, Double(hex >> 8 & 0xFF) / 255, Double(hex & 0xFF) / 255)
}

func fontSize(_ w: Double, _ h: Double) -> Double { min(max(min(w / 13, h / 6.5), 32), 110).rounded() }

func layout(_ cr: OpaquePointer, _ text: String, size: Double) -> OpaquePointer {
    let layout = pango_cairo_create_layout(cr)!
    // Glyphs may sit between whole pixels, or the anchor would jump by up to one from word to word.
    let context = pango_layout_get_context(layout)
    pango_context_set_round_glyph_positions(context, 0)
    let options = cairo_font_options_create()
    cairo_font_options_set_hint_style(options, CAIRO_HINT_STYLE_NONE)
    cairo_font_options_set_hint_metrics(options, CAIRO_HINT_METRICS_OFF)
    cairo_font_options_set_antialias(options, CAIRO_ANTIALIAS_GRAY)
    pango_cairo_context_set_font_options(context, options)
    cairo_font_options_destroy(options)
    pango_layout_context_changed(layout)
    let font = pango_font_description_from_string(fontFamily)
    pango_font_description_set_weight(font, PANGO_WEIGHT_MEDIUM)
    pango_font_description_set_absolute_size(font, size * Double(PANGO_SCALE))
    pango_layout_set_font_description(layout, font)
    pango_font_description_free(font)
    pango_layout_set_text(layout, text, -1)
    return layout
}

func inkBox(_ layout: OpaquePointer) -> (x: Double, y: Double, w: Double, h: Double) {
    var r = PangoRectangle()
    pango_layout_get_extents(layout, &r, nil)
    let s = Double(PANGO_SCALE)
    return (Double(r.x) / s, Double(r.y) / s, Double(r.width) / s, Double(r.height) / s)
}

/// The same geometry as the Mac's `WordView.draw`: guides, and the anchor letter's ink centred on a fixed x.
func drawWord(_ cr: OpaquePointer, _ w: Double, _ h: Double, _ token: Token?, blank: Bool) {
    ink(cr, palette.page)
    cairo_paint(cr)
    let size = fontSize(w, h)
    let (x, y) = ((w * 0.42).rounded(), (h * 0.42).rounded())
    let reach = (size * 1.05).rounded()
    ink(cr, palette.raised)
    for edge in [y - reach, y + reach] { cairo_rectangle(cr, w * 0.12, edge, w * 0.76, 1) }
    cairo_rectangle(cr, x - 1, y - reach, 2, 12)
    cairo_rectangle(cr, x - 1, y + reach - 12, 2, 12)
    cairo_fill(cr)
    guard !blank, let token, !token.text.isEmpty, token.tag != .card else { return }

    let word = layout(cr, token.text, size: size)
    defer { g_object_unref(gpointer(word)) }
    let range = Range(token.anchorRange, in: token.text)
    let from = range.map { token.text.utf8.distance(from: token.text.startIndex, to: $0.lowerBound) } ?? 0
    let to = range.map { token.text.utf8.distance(from: token.text.startIndex, to: $0.upperBound) } ?? 0
    let attributes = pango_attr_list_new()
    // Ligatures would fuse the anchor letter with its neighbour.
    pango_attr_list_insert(attributes, pango_attr_font_features_new("liga=0, clig=0, dlig=0"))
    let c = palette.place
    let red = pango_attr_foreground_new(guint16((c >> 16 & 0xFF) * 257), guint16((c >> 8 & 0xFF) * 257), guint16((c & 0xFF) * 257))!
    red.pointee.start_index = guint(from)
    red.pointee.end_index = guint(to)
    pango_attr_list_insert(attributes, red)
    pango_layout_set_attributes(word, attributes)
    pango_attr_list_unref(attributes)

    var place = PangoRectangle()
    pango_layout_index_to_pos(word, Int32(from), &place)
    var anchor = Double(place.x) / Double(PANGO_SCALE)
    if let range {
        let letter = layout(cr, String(token.text[range]), size: size)
        let box = inkBox(letter)
        if box.w > 0 { anchor += box.x + box.w / 2 }
        g_object_unref(gpointer(letter))
    }
    let ex = layout(cr, "x", size: size)
    let xHeight = inkBox(ex).h
    g_object_unref(gpointer(ex))
    var full = PangoRectangle()
    pango_layout_get_extents(word, nil, &full)
    let width = Double(full.width) / Double(PANGO_SCALE)
    let margin = 24.0
    let scale = max(min((x - margin) / max(anchor, 1), (w - x - margin) / max(width - anchor, 1), 1), 0.3)
    let baseline = Double(pango_layout_get_baseline(word)) / Double(PANGO_SCALE)

    ink(cr, palette.text)
    cairo_save(cr)
    cairo_translate(cr, x, y + xHeight / 2 * scale)
    cairo_scale(cr, scale, scale)
    cairo_move_to(cr, -anchor, -baseline)
    pango_cairo_show_layout(cr, word)
    cairo_restore(cr)
}
