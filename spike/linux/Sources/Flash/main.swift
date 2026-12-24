// THROWAWAY. Answers one question: can words flash smoothly on Linux, drawn from Swift?
import CGtk
import Foundation
import PlayerCore

let version = "smoothness test 1"

func now() -> Double { Double(g_get_monotonic_time()) / 1e6 }

/// The anchor's place, measured from the pixels of every word drawn off screen.
func anchorCheck(_ folder: String) {
    var seen: [(String, Double)] = []
    let (w, h, s) = (1000, 640, 2)
    let words = Sample.chapter.tokens.filter { !$0.text.isEmpty }
    for (n, token) in words.enumerated() {
        let surface = cairo_image_surface_create(CAIRO_FORMAT_RGB24, Int32(w * s), Int32(h * s))!
        cairo_surface_set_device_scale(surface, Double(s), Double(s))
        let cr = cairo_create(surface)!
        drawWord(cr, Double(w), Double(h), token, blank: false)
        cairo_surface_flush(surface)
        let stride = Int(cairo_image_surface_get_stride(surface))
        let data = cairo_image_surface_get_data(surface)!
        var (lo, hi) = (Double.infinity, -Double.infinity)
        // How red a pixel is, 0 to 1, so that soft edges count for the part they cover.
        for px in 0..<w * s {
            var most = 0.0
            for py in 0..<h * s {
                let p = data + py * stride + px * 4
                let (b, g, r) = (Double(p[0]), Double(p[1]), Double(p[2]))
                if r - g > 40, r - b > 25 { most = max(most, (r - g) / Double(0xF3 - 0x8B)) }
            }
            if most > 0 {
                lo = min(lo, Double(px) + 1 - min(most, 1))
                hi = max(hi, Double(px) + min(most, 1))
            }
        }
        if lo < hi { seen.append((token.text, (lo + hi) / 2 / Double(s))) }
        if [0, 1, 20].contains(n) { cairo_surface_write_to_png(surface, "\(folder)/word-\(n).png") }
        cairo_destroy(cr)
        cairo_surface_destroy(surface)
    }
    let xs = seen.map(\.1)
    for (word, x) in seen { print(String(format: "%8.3f  ", x) + word) }
    print(String(format: "anchor: %d of %d words, spread %.3f px at 1x", seen.count, words.count, (xs.max() ?? 0) - (xs.min() ?? 0)))
}

final class Flash {
    let reader: Reader
    var area: UnsafeMutablePointer<GtkWidget>!
    var label: UnsafeMutablePointer<GtkWidget>!
    var window: UnsafeMutablePointer<GtkWidget>!
    var limit = 60.0
    var auto = false
    var out: String?

    struct Change { let frame: gint64, aimed: Double }
    var changes: [Change] = []
    /// When each frame reached the screen, where the desktop says.
    var shown: [gint64: Double] = [:]
    var waiting: [gint64] = []
    var frames: [Double] = []
    var draws: [Double] = []
    var deadlines: [Double] = []
    var refresh = 0.0
    var started: Double?
    var done = false

    init() {
        let one = Sample.chapter
        let weight = one.tokens.reduce(0) { $0 + $1.weight }
        let info = BookInfo(id: "spike", title: "Spike", author: "", chapters: (0..<400).map { _ in .init(title: "Sample", words: one.tokens.count, weight: weight) })
        reader = Reader(book: info, wpm: 400) { _ in one }!
    }

    func begin() {
        reader.play(now())
        if started == nil { started = now() }
        gtk_label_set_text(OpaquePointer(label), "")
    }

    func tick(_ clock: OpaquePointer) {
        let frame = gdk_frame_clock_get_frame_counter(clock)
        let time = Double(gdk_frame_clock_get_frame_time(clock)) / 1e6
        var interval: gint64 = 0
        gdk_frame_clock_get_refresh_info(clock, gint64(time * 1e6), &interval, nil)
        let length = interval > 0 ? Double(interval) / 1e6 : 1.0 / 60
        refresh = length
        // The desktop reports back a few frames later.
        waiting.removeAll { n in
            guard let t = gdk_frame_clock_get_timings(clock, n) else { return true }
            guard gdk_frame_timings_get_complete(t) != 0 else { return false }
            let at = gdk_frame_timings_get_presentation_time(t)
            if at > 0 { shown[n] = Double(at) / 1e6 }
            return true
        }
        guard reader.playing, !done else { return }
        frames.append(time)
        let predicted = gdk_frame_clock_get_current_timings(clock).map { Double(gdk_frame_timings_get_predicted_presentation_time($0)) / 1e6 } ?? 0
        let aimed = predicted > 0 ? predicted : time + length
        let due = reader.deadline
        if every { gtk_widget_queue_draw(area) }
        if reader.tick(aimed, frame: length) {
            changes.append(Change(frame: frame, aimed: aimed))
            deadlines.append(due)
            waiting.append(frame)
            if !still { gtk_widget_queue_draw(area) }
        } else if !still, blank != reader.blank(at: aimed) {
            gtk_widget_queue_draw(area)
        }
        blank = reader.blank(at: aimed)
        if let started, time - started > limit { finish() }
    }
    var blank = false
    /// The control: count frames, draw nothing, to see what the machine misses by itself.
    var still = false
    /// Two more controls: fill with a colour instead of a word, and redraw on every frame.
    var plain = false
    var every = false

    func draw(_ cr: OpaquePointer, _ w: Double, _ h: Double) {
        let start = now()
        if plain {
            ink(cr, changes.count % 2 == 0 ? palette.page : palette.panel)
            cairo_paint(cr)
        } else {
            drawWord(cr, w, h, reader.token, blank: blank)
        }
        if reader.playing { draws.append(now() - start) }
    }

    func finish() {
        reader.pause()
        done = true
        // Give the last frames time to report back.
        g_timeout_add(300, { data in
            MainActor.assumeIsolated { me(data).report() }
            return 0
        }, Unmanaged.passUnretained(self).toOpaque())
    }

    func report() {
        func ms(_ s: Double) -> String { String(format: "%.1f ms", s * 1000) }
        let gaps = zip(frames.dropFirst(), frames).map { $0 - $1 }.filter { $0 < 1 }
        let missed = gaps.filter { $0 > refresh * 1.5 }.count
        let aim = zip(changes, deadlines).map { abs($0.aimed - $1) }.dropFirst()
        let real = zip(changes, deadlines).compactMap { c, d in shown[c.frame].map { $0 - d } }.dropFirst()
        let sorted = real.sorted()
        let middle = sorted.isEmpty ? 0 : sorted[sorted.count / 2]
        let off = sorted.map { abs($0 - middle) }.sorted()
        let d = draws.sorted()
        let backend = String(cString: g_type_name_from_instance(UnsafeMutableRawPointer(gtk_widget_get_display(window)!).assumingMemoryBound(to: GTypeInstance.self)))
        let renderer = gtk_native_get_renderer(gtk_widget_get_native(window)).map { String(cString: g_type_name_from_instance(UnsafeMutableRawPointer($0).assumingMemoryBound(to: GTypeInstance.self))) } ?? "?"
        let text = """
            Asteria \(version)
            GTK \(gtk_get_major_version()).\(gtk_get_minor_version()).\(gtk_get_micro_version()), \(backend), \(renderer)
            Window \(gtk_widget_get_width(window)) x \(gtk_widget_get_height(window)), scale \(gtk_widget_get_scale_factor(window))
            Screen: \(String(format: "%.1f", 1 / refresh)) Hz
            Words: \(changes.count) at \(reader.wpm) wpm
            Frames: \(gaps.count), missed \(missed), longest gap \(ms(gaps.max() ?? 0))
            Aim: at most \(ms(aim.max() ?? 0)) from the due time
            On screen: \(sorted.isEmpty ? "this desktop doesn't say" : "\(sorted.count) words, 95% within \(ms(off[min(off.count * 95 / 100, off.count - 1)])), worst \(ms(off.last ?? 0)), usual delay \(ms(middle))")
            Drawing a word: usually \(ms(d.isEmpty ? 0 : d[d.count / 2])), worst \(ms(d.last ?? 0))
            """
        print(text)
        if let out { try? text.write(toFile: out, atomically: true, encoding: .utf8) }
        if auto { exit(0) }
        gdk_clipboard_set_text(gtk_widget_get_clipboard(window), text)
        gtk_label_set_text(OpaquePointer(label), text + "\n\nCopied. Paste it to Kyle, and say if the words looked smooth\nand if the red letter stayed still.")
    }

    /// Down and up both matter: holding Space reads at half speed.
    func key(_ code: UInt32, down: Bool) -> Bool {
        switch Int32(code) {
        case GDK_KEY_space:
            if done { return true }
            if down {
                if !spaceDown { reader.playing ? reader.spaceDown(now()) : begin() }
                pressed = !spaceDown ? now() : pressed
                spaceDown = true
            } else {
                if reader.slowed { reader.spaceUp(now()) }
                spaceDown = false
                if !reader.playing { gtk_label_set_text(OpaquePointer(label), "Paused. Space goes on.") }
            }
        case GDK_KEY_Left where down: reader.changeSpeed(by: -Reader.step, now())
        case GDK_KEY_Right where down: reader.changeSpeed(by: Reader.step, now())
        case GDK_KEY_Escape where down: exit(0)
        default: return false
        }
        log("key \(code) \(down ? "down" : "up") playing=\(reader.playing) slowed=\(reader.slowed) wpm=\(reader.wpm)")
        return true
    }
    var spaceDown = false
    var pressed = 0.0
    var verbose = false
    func log(_ s: String) { if verbose { try? FileHandle.standardOutput.write(contentsOf: Data((s + "\n").utf8)) } }
}

nonisolated func me(_ data: gpointer?) -> Flash { Unmanaged<Flash>.fromOpaque(data!).takeUnretainedValue() }

func connect(_ object: UnsafeMutableRawPointer, _ signal: String, _ call: GCallback, _ flash: Flash) {
    g_signal_connect_data(object, signal, call, Unmanaged.passUnretained(flash).toOpaque(), nil, GConnectFlags(rawValue: 0))
}

func activate(_ app: UnsafeMutablePointer<GtkApplication>, _ flash: Flash) {
    let window = gtk_application_window_new(app)!
    flash.window = window
    let w = UnsafeMutableRawPointer(window).assumingMemoryBound(to: GtkWindow.self)
    gtk_window_set_title(w, "Asteria smoothness test")
    gtk_window_set_default_size(w, 1000, 640)

    let area = gtk_drawing_area_new()!
    flash.area = area
    gtk_drawing_area_set_draw_func(UnsafeMutableRawPointer(area).assumingMemoryBound(to: GtkDrawingArea.self), { _, cr, w, h, data in
        nonisolated(unsafe) let cr = cr!
        MainActor.assumeIsolated { me(data).draw(cr, Double(w), Double(h)) }
    }, Unmanaged.passUnretained(flash).toOpaque(), nil)
    gtk_widget_add_tick_callback(area, { _, clock, data in
        nonisolated(unsafe) let clock = clock!
        MainActor.assumeIsolated { me(data).tick(clock) }
        return 1
    }, Unmanaged.passUnretained(flash).toOpaque(), nil)

    let label = gtk_label_new("Press Space and read for a minute.\nHold Space for half speed. Left and Right change the speed. Esc quits.")!
    flash.label = label
    gtk_widget_set_valign(label, GTK_ALIGN_END)
    gtk_widget_set_margin_bottom(label, 24)
    gtk_widget_add_css_class(label, "note")
    let css = gtk_css_provider_new()!
    gtk_css_provider_load_from_string(css, ".note { color: #A6ADC8; font-size: 14px; }")
    gtk_style_context_add_provider_for_display(gtk_widget_get_display(window), OpaquePointer(css), 600)

    let overlay = gtk_overlay_new()!
    gtk_overlay_set_child(OpaquePointer(overlay), area)
    gtk_overlay_add_overlay(OpaquePointer(overlay), label)
    gtk_window_set_child(w, overlay)

    let keys = gtk_event_controller_key_new()!
    typealias Press = @convention(c) (gpointer?, guint, guint, GdkModifierType, gpointer?) -> gboolean
    typealias Release = @convention(c) (gpointer?, guint, guint, GdkModifierType, gpointer?) -> Void
    let press: Press = { _, code, _, _, data in MainActor.assumeIsolated { me(data).key(code, down: true) } ? 1 : 0 }
    let release: Release = { _, code, _, _, data in MainActor.assumeIsolated { _ = me(data).key(code, down: false) } }
    connect(UnsafeMutableRawPointer(keys), "key-pressed", unsafeBitCast(press, to: GCallback.self), flash)
    connect(UnsafeMutableRawPointer(keys), "key-released", unsafeBitCast(release, to: GCallback.self), flash)
    gtk_widget_add_controller(window, keys)
    gtk_window_present(w)
    if flash.auto { flash.begin() }
}

let arguments = CommandLine.arguments
func value(_ name: String) -> String? {
    arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
}
if let folder = value("--anchor") {
    anchorCheck(folder)
    exit(0)
}
let flash = Flash()
flash.auto = arguments.contains("--auto")
flash.still = arguments.contains("--still")
flash.plain = arguments.contains("--plain")
flash.every = arguments.contains("--every")
flash.verbose = arguments.contains("--keys")
flash.limit = value("--seconds").flatMap(Double.init) ?? 60
flash.out = value("--out")
let app = gtk_application_new("io.github.codecernis.AsteriaSmoothness", G_APPLICATION_NON_UNIQUE)!
typealias Activate = @convention(c) (UnsafeMutablePointer<GtkApplication>?, gpointer?) -> Void
let onActivate: Activate = { app, data in
    nonisolated(unsafe) let app = app!
    MainActor.assumeIsolated { activate(app, me(data)) }
}
connect(UnsafeMutableRawPointer(app), "activate", unsafeBitCast(onActivate, to: GCallback.self), flash)
exit(g_application_run(UnsafeMutableRawPointer(app).assumingMemoryBound(to: GApplication.self), 0, nil))
