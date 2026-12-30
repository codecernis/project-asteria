import CGtk
import Foundation

/// What the shared code asks of the system. `Mac/Desktop.swift` answers the same names.
enum Desktop {
    static var app: UnsafeMutablePointer<GtkApplication>?
    static var window: Widget?

    /// Seconds on the clock GTK's frames use.
    static func now() -> Double { Double(g_get_monotonic_time()) / 1e6 }

    static func after(_ seconds: Double, _ action: @escaping @MainActor () -> Void) -> Timer { Timer(seconds, action) }

    /// Until the pointer moves; `Window` brings it back.
    static func hidePointer() { if let window { gtk_widget_set_cursor_from_name(window, "none") } }

    /// Held while reading: it needs no key presses, so the desktop would think nobody's there.
    private final class Awake: NSObject {
        let cookie: guint
        init(_ cookie: guint) { self.cookie = cookie }
    }

    static func stayAwake() -> NSObjectProtocol {
        Awake(gtk_application_inhibit(app, window?.to(GtkWindow.self), GTK_APPLICATION_INHIBIT_IDLE, "Reading"))
    }

    static func letSleep(_ token: NSObjectProtocol) {
        if let token = token as? Awake, token.cookie != 0 { gtk_application_uninhibit(app, token.cookie) }
    }

    /// GLib doesn't say where it went.
    nonisolated static func trash(_ file: URL) throws -> URL? {
        let f = g_file_new_for_path(file.path)
        defer { g_object_unref(gpointer(f)) }
        var error: UnsafeMutablePointer<GError>?
        guard g_file_trash(f, nil, &error) == 0 else { return nil }
        defer { g_error_free(error) }
        throw NSError(domain: "Trash", code: 1, userInfo: [NSLocalizedDescriptionKey: error.map { String(cString: $0.pointee.message) } ?? ""])
    }

    /// Opens the folder a file is in, with the file picked where the file manager can.
    static func reveal(_ file: URL) {
        let f = g_file_new_for_path(file.path)
        let launcher = gtk_file_launcher_new(f)
        gtk_file_launcher_open_containing_folder(launcher, window?.to(GtkWindow.self), nil, nil, nil)
        g_object_unref(gpointer(f))
        g_object_unref(gpointer(launcher))
    }

    static func open(_ folder: URL) {
        let f = g_file_new_for_path(folder.path)
        let launcher = gtk_file_launcher_new(f)
        gtk_file_launcher_launch(launcher, window?.to(GtkWindow.self), nil, nil, nil)
        g_object_unref(gpointer(f))
        g_object_unref(gpointer(launcher))
    }

    /// GTK runs the main loop, and knows nothing of Swift's main queue. Without this no task, import or timer would ever come back.
    static func runMainQueue() {
        g_unix_fd_add(_dispatch_get_main_queue_handle_4CF(), G_IO_IN, { fd, _, _ in
            var count: UInt64 = 0
            _ = read(fd, &count, 8)
            _dispatch_main_queue_callback_4CF(nil)
            return 1
        }, nil)
    }
}

/// A one-off timer on GTK's loop. Foundation's needs a run loop that nobody runs here.
final class Timer {
    private var id: guint = 0
    private let action: @MainActor () -> Void

    init(_ seconds: Double, _ action: @escaping @MainActor () -> Void) {
        self.action = action
        id = g_timeout_add_full(G_PRIORITY_DEFAULT, guint(seconds * 1000), { data in
            MainActor.assumeIsolated {
                let timer = Unmanaged<Timer>.fromOpaque(data!).takeUnretainedValue()
                timer.id = 0
                timer.action()
            }
            return 0
        }, Unmanaged.passRetained(self).toOpaque(), { Unmanaged<Timer>.fromOpaque($0!).release() })
    }

    func invalidate() {
        guard id != 0 else { return }
        g_source_remove(id)
        id = 0
    }
}

/// Says when a folder's contents change, or that the folder itself is gone.
final class FolderEvents {
    private let monitor: OpaquePointer

    init?(_ folder: URL, _ changed: @escaping (_ gone: Bool) -> Void) {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue else { return nil }
        let file = g_file_new_for_path(folder.path)
        defer { g_object_unref(gpointer(file)) }
        guard let made = g_file_monitor_directory(file, G_FILE_MONITOR_NONE, nil, nil) else { return nil }
        // An opaque type to Swift on some versions of GLib and not on others.
        monitor = OpaquePointer(UnsafeMutableRawPointer(made))
        on(monitor.raw, "changed", folder: folder.path) { changed($0) }
    }

    func cancel() {
        let m = monitor.raw.assumingMemoryBound(to: GFileMonitor.self)
        if g_file_monitor_is_cancelled(m) == 0 {
            g_file_monitor_cancel(m)
            g_object_unref(gpointer(m))
        }
    }

    private func on(_ object: UnsafeMutableRawPointer, _ signal: String, folder: String, _ f: @escaping @MainActor (Bool) -> Void) {
        typealias Changed = @MainActor (Bool) -> Void
        final class Listener {
            let folder: String
            let f: Changed
            init(_ folder: String, _ f: @escaping Changed) { (self.folder, self.f) = (folder, f) }
        }
        let c: @convention(c) (gpointer?, OpaquePointer?, OpaquePointer?, GFileMonitorEvent, gpointer?) -> Void = { _, file, _, event, data in
            let path = file.flatMap { g_file_get_path($0) }
            let name = path.map { String(cString: $0) }
            g_free(path)
            MainActor.assumeIsolated {
                let listener = Unmanaged<Listener>.fromOpaque(data!).takeUnretainedValue()
                let itself = name == nil || name == listener.folder
                let gone = event == G_FILE_MONITOR_EVENT_UNMOUNTED
                    || itself && (event == G_FILE_MONITOR_EVENT_DELETED || event == G_FILE_MONITOR_EVENT_MOVED_OUT || event == G_FILE_MONITOR_EVENT_RENAMED)
                listener.f(gone)
            }
        }
        g_signal_connect_data(
            object, signal, unsafeBitCast(c, to: GCallback.self), Unmanaged.passRetained(Listener(folder, f)).toOpaque(),
            { data, _ in Unmanaged<AnyObject>.fromOpaque(data!).release() }, GConnectFlags(rawValue: 0))
    }
}
