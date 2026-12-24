import CGtk
import Foundation
import Observation

/// The thin layer between Swift and GTK: closures for signals, and a few widgets by name.
typealias Widget = UnsafeMutablePointer<GtkWidget>

extension OpaquePointer { var raw: UnsafeMutableRawPointer { UnsafeMutableRawPointer(self) } }
extension UnsafeMutablePointer {
    var raw: UnsafeMutableRawPointer { UnsafeMutableRawPointer(self) }
    var opaque: OpaquePointer { OpaquePointer(self) }
    func to<T>(_: T.Type) -> UnsafeMutablePointer<T> { raw.assumingMemoryBound(to: T.self) }
}
extension OpaquePointer { var widget: Widget { raw.assumingMemoryBound(to: GtkWidget.self) } }

/// Keeps a closure alive for as long as GTK may call it.
nonisolated final class Held<F> {
    let call: F
    init(_ call: F) { self.call = call }
}

nonisolated func held<F>(_ data: gpointer?, _: F.Type) -> F { Unmanaged<Held<F>>.fromOpaque(data!).takeUnretainedValue().call }
nonisolated private let letGo: GClosureNotify = { data, _ in if let data { Unmanaged<AnyObject>.fromOpaque(data).release() } }

@discardableResult
private func connect<F>(_ object: UnsafeMutableRawPointer, _ signal: String, _ callback: GCallback, _ f: F) -> gulong {
    g_signal_connect_data(object, signal, callback, Unmanaged.passRetained(Held(f)).toOpaque(), letGo, GConnectFlags(rawValue: 0))
}

typealias Act = @MainActor () -> Void
typealias Ask = @MainActor () -> Bool
typealias At = @MainActor (Double, Double) -> Void
typealias Press = @MainActor (Int, Double, Double) -> Void
typealias Scrolled = @MainActor (_ pixels: Double) -> Void
private typealias ScrolledBy = @MainActor (Double, Bool) -> Void
typealias KeyPressed = @MainActor (UInt32, UInt32, GdkModifierType) -> Bool

/// A signal that only says it happened.
func on(_ object: UnsafeMutableRawPointer, _ signal: String, _ f: @escaping Act) {
    let c: @convention(c) (gpointer?, gpointer?) -> Void = { _, d in MainActor.assumeIsolated { held(d, Act.self)() } }
    connect(object, signal, unsafeBitCast(c, to: GCallback.self), f)
}

/// A property changed.
func onNotify(_ object: UnsafeMutableRawPointer, _ property: String, _ f: @escaping Act) {
    let c: @convention(c) (gpointer?, gpointer?, gpointer?) -> Void = { _, _, d in MainActor.assumeIsolated { held(d, Act.self)() } }
    connect(object, "notify::\(property)", unsafeBitCast(c, to: GCallback.self), f)
}

/// A signal whose answer matters.
func onAsk(_ object: UnsafeMutableRawPointer, _ signal: String, _ f: @escaping Ask) {
    let c: @convention(c) (gpointer?, gpointer?) -> gboolean = { _, d in MainActor.assumeIsolated { held(d, Ask.self)() } ? 1 : 0 }
    connect(object, signal, unsafeBitCast(c, to: GCallback.self), f)
}

func onAt(_ object: UnsafeMutableRawPointer, _ signal: String, _ f: @escaping At) {
    let c: @convention(c) (gpointer?, Double, Double, gpointer?) -> Void = { _, x, y, d in MainActor.assumeIsolated { held(d, At.self)(x, y) } }
    connect(object, signal, unsafeBitCast(c, to: GCallback.self), f)
}

/// A press or release on a widget; `button` 0 is any. Holds the click, so nothing under it hears it too.
func onPress(_ widget: Widget, _ signal: String = "pressed", button: UInt32 = 1, _ f: @escaping Press) {
    let gesture = gtk_gesture_click_new()!
    gtk_gesture_single_set_button(gesture, button)
    let c: @convention(c) (gpointer?, gint, Double, Double, gpointer?) -> Void = { _, n, x, y, d in
        MainActor.assumeIsolated { held(d, Press.self)(Int(n), x, y) }
    }
    connect(gesture.raw, signal, unsafeBitCast(c, to: GCallback.self), f)
    gtk_widget_add_controller(widget, gesture)
}

/// `line` is how far one click of a wheel goes; a touchpad already counts in pixels.
func onScroll(_ widget: Widget, line: Double, _ f: @escaping Scrolled) {
    let controller = gtk_event_controller_scroll_new(GTK_EVENT_CONTROLLER_SCROLL_VERTICAL)!
    let c: @convention(c) (OpaquePointer?, Double, Double, gpointer?) -> gboolean = { controller, _, y, d in
        let wheel = gtk_event_controller_scroll_get_unit(controller) == GDK_SCROLL_UNIT_WHEEL
        MainActor.assumeIsolated { held(d, ScrolledBy.self)(y, wheel) }
        return 1
    }
    let by: ScrolledBy = { y, wheel in f(wheel ? y * line : y) }
    connect(controller.raw, "scroll", unsafeBitCast(c, to: GCallback.self), by)
    gtk_widget_add_controller(widget, controller)
}

/// Every key that goes down or comes up in a window, before anything in it hears of them.
func onKeys(_ window: Widget, down: @escaping KeyPressed, up: @escaping KeyPressed) {
    let controller = gtk_event_controller_key_new()!
    gtk_event_controller_set_propagation_phase(controller, GTK_PHASE_CAPTURE)
    let pressed: @convention(c) (gpointer?, guint, guint, GdkModifierType, gpointer?) -> gboolean = { _, value, code, state, d in
        MainActor.assumeIsolated { held(d, KeyPressed.self)(value, code, state) } ? 1 : 0
    }
    let released: @convention(c) (gpointer?, guint, guint, GdkModifierType, gpointer?) -> Void = { _, value, code, state, d in
        MainActor.assumeIsolated { _ = held(d, KeyPressed.self)(value, code, state) }
    }
    connect(controller.raw, "key-pressed", unsafeBitCast(pressed, to: GCallback.self), down)
    connect(controller.raw, "key-released", unsafeBitCast(released, to: GCallback.self), up)
    gtk_widget_add_controller(window, controller)
}

/// Ends an `observe` when what it draws is gone.
final class Watch { var on = true }

/// Runs `render` now, and again whenever anything observed that it read has changed.
func observe(_ watch: Watch? = nil, _ render: @escaping Act) {
    if watch?.on == false { return }
    withObservationTracking(render) { DispatchQueue.main.async { MainActor.assumeIsolated { observe(watch, render) } } }
}

// MARK: Widgets

func stack(_ orientation: GtkOrientation, _ spacing: Int = 0, _ children: [Widget] = [], css: String? = nil) -> Widget {
    let w = gtk_box_new(orientation, gint(spacing))!
    for child in children { gtk_box_append(w.to(GtkBox.self), child) }
    if let css { style(w, css) }
    return w
}

func style(_ w: Widget, _ css: String) { for name in css.split(separator: " ") { gtk_widget_add_css_class(w, String(name)) } }

func label(_ text: String, css: String? = nil, wraps: Bool = false) -> Widget {
    let w = gtk_label_new(text)!
    gtk_label_set_xalign(w.opaque, 0)
    if wraps {
        gtk_label_set_wrap(w.opaque, 1)
        gtk_label_set_wrap_mode(w.opaque, PANGO_WRAP_WORD_CHAR)
    }
    if let css { style(w, css) }
    return w
}

func button(_ text: String, css: String = "pill", _ f: @escaping Act) -> Widget {
    let w = gtk_button_new_with_label(text)!
    style(w, css)
    // The keys belong to the app: Space must never press whatever was clicked last.
    gtk_widget_set_focusable(w, 0)
    gtk_widget_set_valign(w, GTK_ALIGN_CENTER)
    on(w.raw, "clicked", f)
    return w
}

func spacer() -> Widget {
    let w = stack(GTK_ORIENTATION_HORIZONTAL)
    gtk_widget_set_hexpand(w, 1)
    return w
}

func clear(_ w: Widget) { while let child = gtk_widget_get_first_child(w) { gtk_box_remove(w.to(GtkBox.self), child) } }

func margins(_ w: Widget, top: Int = 0, bottom: Int = 0, sides: Int = 0) {
    gtk_widget_set_margin_top(w, gint(top))
    gtk_widget_set_margin_bottom(w, gint(bottom))
    gtk_widget_set_margin_start(w, gint(sides))
    gtk_widget_set_margin_end(w, gint(sides))
}

func fill(_ w: Widget) {
    gtk_widget_set_hexpand(w, 1)
    gtk_widget_set_vexpand(w, 1)
}

typealias Paint = @MainActor (_ cr: OpaquePointer, _ width: Double, _ height: Double) -> Void

/// A widget drawn by hand.
func canvas(_ paint: @escaping Paint) -> Widget {
    let w = gtk_drawing_area_new()!
    gtk_drawing_area_set_draw_func(w.to(GtkDrawingArea.self), { _, cr, width, height, data in
        nonisolated(unsafe) let cr = cr!
        MainActor.assumeIsolated { held(data, Paint.self)(cr, Double(width), Double(height)) }
    }, Unmanaged.passRetained(Held(paint)).toOpaque(), { data in Unmanaged<AnyObject>.fromOpaque(data!).release() })
    return w
}

func onResize(_ area: Widget, _ f: @escaping At) {
    let c: @convention(c) (gpointer?, gint, gint, gpointer?) -> Void = { _, w, h, d in MainActor.assumeIsolated { held(d, At.self)(Double(w), Double(h)) } }
    connect(area.raw, "resize", unsafeBitCast(c, to: GCallback.self), f)
}

func show(_ w: Widget, _ visible: Bool) { if (gtk_widget_get_visible(w) != 0) != visible { gtk_widget_set_visible(w, visible ? 1 : 0) } }

/// Drawn, but clicks go to what's under it.
func passive(_ w: Widget) -> Widget {
    gtk_widget_set_can_target(w, 0)
    return w
}

/// Soft edges for what floats over the page.
func shadow(_ cr: OpaquePointer, _ r: CGRect, radius: Double, blur: Double = 10, dy: Double = 5, strength: Double = 0.35) {
    // From the outside in, each layer adding what's missing to a blurred edge's strength there.
    let steps = 24
    var there = 0.0
    for i in 0...steps {
        let out = blur * (1 - 2 * Double(i) / Double(steps))
        let wanted = strength * erfc(out / (blur / 2) / 2.0.squareRoot()) / 2
        let layer = r.insetBy(dx: -out, dy: -out)
        guard layer.width > 0, layer.height > 0 else { return }
        paint(cr, Ink(0, 1 - (1 - wanted) / (1 - there)), layer.offsetBy(dx: 0, dy: dy), radius: max(radius + out, blur / 2))
        there = wanted
    }
}
