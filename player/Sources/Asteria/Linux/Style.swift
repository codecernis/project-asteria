import CGtk
import Foundation
import PlayerCore

/// The app's looks for GTK's own widgets, in the theme's colours.
enum Style {
    private static let provider = gtk_css_provider_new()!
    private static var added = false

    static func apply() {
        guard let display = gdk_display_get_default() else { return }
        if !added {
            gtk_style_context_add_provider_for_display(display, provider.opaque, guint(GTK_STYLE_PROVIDER_PRIORITY_APPLICATION))
            added = true
        }
        // For what isn't ours to draw: questions and file windows.
        asteria_prefer_dark(Theme.palette.isDark ? 1 : 0)
        gtk_css_provider_load_from_string(provider, sheet)
    }

    private static var sheet: String {
        func c(_ path: KeyPath<Theme.Type, Int>, _ alpha: Double = 1) -> String { Ink(path, alpha).css }
        return """
        .asteria { background: \(c(\.base)); color: \(c(\.text)); }
        .asteria headerbar { background: \(c(\.base)); color: \(c(\.subtext)); box-shadow: none; border: none; min-height: 34px; padding: 0 6px; }
        .asteria headerbar windowcontrols button { color: \(c(\.subtext)); min-height: 24px; min-width: 24px; }
        .asteria .bar-name { font: 500 13px \(Theme.family(Theme.face)); color: \(c(\.subtext)); }
        .asteria .bar-chapter { font-size: 13px; color: \(c(\.subtext)); }
        .asteria .big { font: 500 32px \(Theme.serif); }
        .asteria .medium { font: 500 26px \(Theme.serif); }
        .asteria label { font-size: 13px; }
        .asteria label.body { font-size: 14px; }
        .asteria label.title { font-size: 13px; font-weight: 500; }
        .asteria label.subtext { color: \(c(\.subtext)); }
        .asteria label.faint { color: \(c(\.faint)); }
        .asteria label.help { color: \(c(\.faint)); font-size: 12px; }
        .asteria label.teal { color: \(c(\.teal)); }
        .asteria label.error { color: \(c(\.error)); }
        .asteria label.path { font-family: monospace; color: \(c(\.subtext)); }
        .asteria button.pill { background: \(c(\.surface)); color: \(c(\.text)); border: none; box-shadow: none; outline: none;
            border-radius: 99px; padding: 5px 14px; min-height: 18px; font-weight: 500; text-shadow: none; }
        .asteria button.small { padding: 2px 10px; }
        .asteria button.pill:hover { background: \(c(\.overlay, 0.5)); }
        .asteria button.pill:active { opacity: 0.75; }
        .asteria button.pill:disabled { opacity: 0.45; }
        .asteria button.plain { background: none; border: none; box-shadow: none; outline: none; color: \(c(\.subtext)); padding: 0 6px; min-height: 20px; min-width: 20px; }
        .asteria .panel { background: \(c(\.mantle)); border: 1px solid \(c(\.surface)); border-radius: 10px; }
        .asteria .rows { padding: 0 14px; }
        .asteria .line { background: \(c(\.surface, 0.6)); min-height: 1px; }
        .asteria .row { padding: 0 14px; min-height: 38px; }
        .asteria button.problem { background: \(c(\.error)); color: \(c(\.mantle)); border-radius: 16px; padding: 8px 14px; border: none; box-shadow: none; outline: none; }
        .asteria button.problem label { color: \(c(\.mantle)); }
        .asteria .float { background: \(c(\.mantle)); border: 1px solid \(c(\.surface)); border-radius: 14px; box-shadow: 0 6px 24px rgba(0,0,0,0.4); }
        .asteria entry.search { background: none; border: none; box-shadow: none; outline: none; color: \(c(\.text)); caret-color: \(c(\.text)); font-size: 15px; padding: 0 18px; min-height: 48px; }
        .asteria entry.search placeholder { color: \(c(\.faint)); }
        .asteria scrolledwindow undershoot, .asteria scrolledwindow overshoot { background: none; box-shadow: none; }
        .asteria popover contents { background: \(c(\.mantle)); color: \(c(\.text)); border: 1px solid \(c(\.surface)); border-radius: 10px; padding: 5px; }
        .asteria popover button { background: none; border: none; box-shadow: none; outline: none; color: \(c(\.text)); padding: 4px 10px; min-height: 20px; border-radius: 6px; font-weight: 400; }
        .asteria popover button:hover { background: \(c(\.surface)); }
        .asteria popover button:disabled label { color: \(c(\.faint)); opacity: 0.7; }
        .asteria .choice { background: \(c(\.base)); border: 1px solid \(c(\.surface)); border-radius: 99px; padding: 2px; }
        .asteria .choice button { background: none; border: none; box-shadow: none; outline: none; color: \(c(\.subtext)); padding: 0 10px; min-height: 22px; border-radius: 99px; font-weight: 400; }
        .asteria .choice button.on { background: \(c(\.surface)); color: \(c(\.text)); font-weight: 500; }
        .asteria button.tab { background: none; border: none; box-shadow: none; outline: none; color: \(c(\.faint)); padding: 0 18px; min-height: 34px; border-radius: 10px; font-weight: 500; }
        .asteria button.tab.on { background: \(c(\.surface)); color: \(c(\.text)); }
        """
    }
}
