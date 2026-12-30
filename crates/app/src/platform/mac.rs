use std::cell::{Cell, RefCell};
use std::ffi::CString;
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::ptr::NonNull;

use block2::RcBlock;
use objc2::rc::Retained;
use objc2::runtime::{AnyClass, AnyObject, Imp, NSObjectProtocol, ProtocolObject, Sel};
use objc2::{DefinedClass, MainThreadMarker, MainThreadOnly, define_class, msg_send, sel};
use objc2_app_kit::{
    NSApplication, NSApplicationActivationOptions, NSCursor, NSEvent, NSEventModifierFlags, NSEventType, NSModalResponse, NSModalResponseOK, NSOpenPanel,
    NSRunningApplication, NSView, NSWindow, NSWorkspace, NSWorkspaceOpenConfiguration,
    NSWorkspaceScreensDidSleepNotification,
};
use objc2_foundation::{
    NSActivityOptions, NSArray, NSBundle, NSFileManager, NSNotification, NSObject, NSPoint, NSProcessInfo, NSRect, NSRunLoop, NSRunLoopCommonModes, NSString, NSURL,
};
use objc2_quartz_core::{CADisplayLink, CAFrameRateRange};
use objc2_uniform_type_identifiers::UTType;
use slint::PlatformError;
use slint::winit_030::winit::raw_window_handle::{HasWindowHandle, RawWindowHandle};
use slint::winit_030::winit::platform::macos::WindowAttributesExtMacOS;
use slint::winit_030::winit::window::{Window, WindowAttributes};

use super::{Choose, Frame, Opener};

/// Seconds, on the clock the display link uses.
pub fn now() -> f64 {
    let mut time = libc::timespec { tv_sec: 0, tv_nsec: 0 };
    // SAFETY: it fills in the struct it's given.
    unsafe { libc::clock_gettime(libc::CLOCK_UPTIME_RAW, &mut time) };
    time.tv_sec as f64 + time.tv_nsec as f64 / 1e9
}

struct Ticking {
    tick: Box<dyn Fn(Frame)>,
}

define_class!(
    #[unsafe(super = NSObject)]
    #[thread_kind = MainThreadOnly]
    #[ivars = Ticking]
    struct Target;

    unsafe impl NSObjectProtocol for Target {}

    impl Target {
        #[unsafe(method(step:))]
        fn step(&self, link: &CADisplayLink) {
            let (now, shown_at) = (link.timestamp(), link.targetTimestamp());
            (self.ivars().tick)(Frame { shown_at, length: shown_at - now });
        }
    }
);

/// Calls back before each frame, saying when it will be on screen, but only while it's running.
pub struct Clock {
    link: Retained<CADisplayLink>,
    running: Cell<bool>,
}

impl Clock {
    pub fn new(window: &Window, tick: impl Fn(Frame) + 'static) -> Option<Clock> {
        let main = MainThreadMarker::new()?;
        let RawWindowHandle::AppKit(handle) = window.window_handle().ok()?.as_raw() else { return None };
        // SAFETY: winit's handle points at its live NSView, and this is the main thread.
        let view: &NSView = unsafe { handle.ns_view.cast().as_ref() };
        let target = Target::alloc(main).set_ivars(Ticking { tick: Box::new(tick) });
        // SAFETY: `init` is NSObject's, and `step:` takes the one argument a display link sends.
        let link = unsafe {
            let target: Retained<Target> = msg_send![super(target), init];
            view.displayLinkWithTarget_selector(&target, sel!(step:))
        };
        link.setPreferredFrameRateRange(CAFrameRateRange::new(60.0, 120.0, 120.0));
        link.setPaused(true);
        // SAFETY: the main run loop, on the main thread.
        unsafe { link.addToRunLoop_forMode(&NSRunLoop::mainRunLoop(), NSRunLoopCommonModes) };
        Some(Clock { link, running: Cell::new(false) })
    }

    pub fn run(&self, on: bool) {
        if self.running.replace(on) != on {
            self.link.setPaused(!on);
        }
    }
}

impl Drop for Clock {
    fn drop(&mut self) {
        self.link.invalidate();
    }
}

/// Until it's moved.
pub fn hide_pointer(_: &Window) {
    NSCursor::setHiddenUntilMouseMoves(true);
}

/// The system shows it again by itself.
pub fn pointer_moved(_: &Window) {}

pub fn reduces_motion() -> bool {
    NSWorkspace::sharedWorkspace().accessibilityDisplayShouldReduceMotion()
}

/// The screen stays on for as long as this is held.
pub struct Awake(Retained<ProtocolObject<dyn NSObjectProtocol>>);

pub fn stay_awake() -> Option<Awake> {
    let options = NSActivityOptions::UserInitiated | NSActivityOptions::IdleDisplaySleepDisabled;
    Some(Awake(NSProcessInfo::processInfo().beginActivityWithOptions_reason(options, &NSString::from_str("Reading"))))
}

impl Drop for Awake {
    fn drop(&mut self) {
        // SAFETY: it's the token `beginActivity` gave, ended once.
        unsafe { NSProcessInfo::processInfo().endActivity(&self.0) };
    }
}

/// The one menu bar is the book window's. Slint would swap in its own whenever Settings came forward.
pub fn start(renderer: &str) -> Result<(), PlatformError> {
    let backend = i_slint_backend_winit::Backend::builder().with_renderer_name(renderer).with_window_attributes_hook(window_attributes)
        .with_default_menu_bar(false).build()?;
    slint::platform::set_platform(Box::new(backend)).map_err(|error| PlatformError::from(error.to_string()))
}

thread_local! {
    static MAY_LEAVE: RefCell<Option<Box<dyn Fn() -> bool>>> = const { RefCell::new(None) };
}

/// Quit from the Dock, a log-out or a shutdown never gets as far as the end of `main`, so it's asked here whether the app
/// may go, and this has to leave everything saved.
pub fn on_leave(may: impl Fn() -> bool + 'static) {
    const CANCEL: usize = 0;
    const NOW: usize = 1;
    extern "C-unwind" fn should_terminate(_: *mut AnyObject, _: Sel, _: *mut AnyObject) -> usize {
        MAY_LEAVE.with_borrow(|may| if may.as_ref().is_none_or(|may| may()) { NOW } else { CANCEL })
    }
    MAY_LEAVE.set(Some(Box::new(may)));
    let Some(main) = MainThreadMarker::new() else { return };
    let Some(delegate) = NSApplication::sharedApplication(main).delegate() else { return };
    let class: *const AnyClass = AsRef::<AnyObject>::as_ref(&*delegate).class();
    // SAFETY: winit's delegate doesn't answer this message itself, and the types are the ones AppKit asks with: an object
    // and a selector, then the application, for an NSUInteger.
    unsafe {
        let ask: extern "C-unwind" fn(*mut AnyObject, Sel, *mut AnyObject) -> usize = should_terminate;
        objc2::ffi::class_addMethod(class.cast_mut(), sel!(applicationShouldTerminate:), std::mem::transmute::<_, Imp>(ask), c"Q@:@".as_ptr());
        // Which messages a delegate answers is only looked up when it's set.
        let app = NSApplication::sharedApplication(main);
        app.setDelegate(None);
        app.setDelegate(Some(&delegate));
    }
}

pub fn on_screen_sleep(act: impl Fn() + 'static) {
    let block = RcBlock::new(move |_: NonNull<NSNotification>| act());
    let center = NSWorkspace::sharedWorkspace().notificationCenter();
    // SAFETY: with no queue it's called on the thread that posts it, which for this one is the main thread.
    let watch = unsafe { center.addObserverForName_object_queue_usingBlock(Some(NSWorkspaceScreensDidSleepNotification), None, None, &block) };
    // For as long as the app runs.
    std::mem::forget(watch);
}

/// Opens where it was left, the size it was; in the middle the first time.
pub fn remember_place(window: &Window) {
    let Ok(RawWindowHandle::AppKit(handle)) = window.window_handle().map(|h| h.as_raw()) else { return };
    // SAFETY: winit's handle points at its live NSView, and this is the main thread.
    let view: &NSView = unsafe { handle.ns_view.cast().as_ref() };
    if let Some(window) = view.window() {
        window.center();
        window.setFrameAutosaveName(&NSString::from_str("main"));
    }
}

/// The page goes right up to the top, with the window's three buttons over it.
fn window_attributes(attributes: WindowAttributes) -> WindowAttributes {
    attributes.with_titlebar_transparent(true).with_title_hidden(true).with_fullsize_content_view(true)
        .with_resizable(!crate::selftest::requested())
}

/// What Activity Monitor calls Memory, in MB.
pub fn footprint() -> f64 {
    // SAFETY: it fills in the struct it's given, which is the one this flavour asks for.
    unsafe {
        let mut info: libc::rusage_info_v4 = std::mem::zeroed();
        let done = libc::proc_pid_rusage(libc::getpid(), libc::RUSAGE_INFO_V4, (&raw mut info).cast());
        if done == 0 { info.ri_phys_footprint as f64 / 1_048_576.0 } else { 0.0 }
    }
}

/// For self-tests: a key through the app's own event queue, so the real key handling runs.
pub fn post_key(window: &Window, down: bool, code: u16, typed: &str, command: bool) {
    post_key_with(window, down, code, typed, Held { command, ..Held::default() });
}

/// What a posted key says about itself besides which key it is.
#[derive(Clone, Copy, Debug, Default)]
pub struct Held {
    pub command: bool,
    pub shift: bool,
    /// Sent by the system because the key is still down.
    pub repeat: bool,
}

pub fn post_key_with(window: &Window, down: bool, code: u16, typed: &str, held: Held) {
    let Some(main) = MainThreadMarker::new() else { return };
    let Ok(RawWindowHandle::AppKit(handle)) = window.window_handle().map(|h| h.as_raw()) else { return };
    // SAFETY: winit's handle points at its live NSView, and this is the main thread.
    let view: &NSView = unsafe { handle.ns_view.cast().as_ref() };
    let number = view.window().map_or(0, |w| w.windowNumber());
    let typed = NSString::from_str(typed);
    let mut flags = NSEventModifierFlags::empty();
    flags.set(NSEventModifierFlags::Command, held.command);
    flags.set(NSEventModifierFlags::Shift, held.shift);
    let event = NSEvent::keyEventWithType_location_modifierFlags_timestamp_windowNumber_context_characters_charactersIgnoringModifiers_isARepeat_keyCode(
        if down { NSEventType::KeyDown } else { NSEventType::KeyUp }, NSPoint::ZERO, flags, now(), number, None, &typed, &typed, held.repeat, code);
    if let Some(event) = event {
        NSApplication::sharedApplication(main).postEvent_atStart(&event, false);
    }
}

/// For self-tests: ⌘ with a key exactly as a keyboard sends it, with the letters macOS itself gives that key.
pub fn post_command(code: u16) {
    use objc2_core_graphics::{CGEvent, CGEventFlags};
    let Some(main) = MainThreadMarker::new() else { return };
    for down in [true, false] {
        let made = CGEvent::new_keyboard_event(None, code, down);
        CGEvent::set_flags(made.as_deref(), CGEventFlags::MaskCommand);
        if let Some(event) = made.and_then(|made| NSEvent::eventWithCGEvent(&made)) {
            NSApplication::sharedApplication(main).postEvent_atStart(&event, false);
        }
    }
}

/// For self-tests: a turn of the wheel over the middle of the window, in points, as a trackpad sends it.
pub fn post_wheel(window: &Window, by: i32) {
    use objc2_app_kit::NSScreen;
    use objc2_core_graphics::{CGEvent, CGScrollEventUnit};
    let Some(main) = MainThreadMarker::new() else { return };
    let Ok(RawWindowHandle::AppKit(handle)) = window.window_handle().map(|h| h.as_raw()) else { return };
    // SAFETY: winit's handle points at its live NSView, and this is the main thread.
    let view: &NSView = unsafe { handle.ns_view.cast().as_ref() };
    let Some(host) = view.window() else { return };
    let size = view.frame().size;
    // An event made this way has no window, so its place on screen is read as the place in the window, from the bottom.
    let screen = NSScreen::screens(main).iter().next().map_or(0.0, |s| s.frame().size.height);
    let made = CGEvent::new_scroll_wheel_event2(None, CGScrollEventUnit::Pixel, 1, by, 0, 0);
    CGEvent::set_location(made.as_deref(), NSPoint::new(size.width / 2.0, screen - size.height / 2.0));
    if let Some(event) = made.and_then(|made| NSEvent::eventWithCGEvent(&made)) {
        host.sendEvent(&event);
    }
}

/// What a self-test does with the mouse.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mouse {
    Down,
    Drag,
    Up,
}

/// For self-tests: the left button through the app's own event queue. `x` and `y` are points from the top left of the page.
pub fn post_mouse(window: &Window, what: Mouse, x: f64, y: f64) {
    let Some(main) = MainThreadMarker::new() else { return };
    let Ok(RawWindowHandle::AppKit(handle)) = window.window_handle().map(|h| h.as_raw()) else { return };
    // SAFETY: winit's handle points at its live NSView, and this is the main thread.
    let view: &NSView = unsafe { handle.ns_view.cast().as_ref() };
    let number = view.window().map_or(0, |w| w.windowNumber());
    let kind = match what {
        Mouse::Down => NSEventType::LeftMouseDown,
        Mouse::Drag => NSEventType::LeftMouseDragged,
        Mouse::Up => NSEventType::LeftMouseUp,
    };
    // AppKit counts from the bottom.
    let at = NSPoint::new(x, view.frame().size.height - y);
    let event = NSEvent::mouseEventWithType_location_modifierFlags_timestamp_windowNumber_context_eventNumber_clickCount_pressure(
        kind, at, NSEventModifierFlags::empty(), now(), number, None, 0, 1, if what == Mouse::Up { 0.0 } else { 1.0 });
    if let Some(event) = event {
        NSApplication::sharedApplication(main).postEvent_atStart(&event, false);
    }
}

/// Something on screen, as a screen reader sees it, with its middle in points from the top left of the page.
#[derive(Clone, Debug)]
pub struct Control {
    pub role: String,
    pub label: String,
    pub value: String,
    pub x: f64,
    pub y: f64,
}

/// For self-tests: everything the window tells a screen reader about, so a click can land on a button by its name.
pub fn controls(window: &Window) -> Vec<Control> {
    let Ok(RawWindowHandle::AppKit(handle)) = window.window_handle().map(|h| h.as_raw()) else { return Vec::new() };
    // SAFETY: winit's handle points at its live NSView, and this is the main thread.
    let view: &NSView = unsafe { handle.ns_view.cast().as_ref() };
    let Some(on) = view.window() else { return Vec::new() };
    let mut all = Vec::new();
    walk(view, &on, view.frame().size.height, 0, &mut all);
    all
}

fn walk(node: &AnyObject, window: &NSWindow, tall: f64, depth: usize, all: &mut Vec<Control>) {
    // SAFETY: each is asked only of an object that says it answers it, and returns what NSAccessibility says it does.
    unsafe {
        let answers = |what| -> bool { msg_send![node, respondsToSelector: what] };
        let text = |what| -> String {
            if !answers(what) {
                return String::new();
            }
            let got: Option<Retained<AnyObject>> = if what == sel!(accessibilityRole) {
                msg_send![node, accessibilityRole]
            } else if what == sel!(accessibilityTitle) {
                msg_send![node, accessibilityTitle]
            } else if what == sel!(accessibilityLabel) {
                msg_send![node, accessibilityLabel]
            } else {
                msg_send![node, accessibilityValue]
            };
            got.map_or_else(String::new, |o| {
                let said: Retained<NSString> = msg_send![&*o, description];
                said.to_string()
            })
        };
        if answers(sel!(accessibilityRole)) && answers(sel!(accessibilityFrame)) {
            let frame: NSRect = msg_send![node, accessibilityFrame];
            let at = window.convertRectFromScreen(frame);
            let (title, label) = (text(sel!(accessibilityTitle)), text(sel!(accessibilityLabel)));
            all.push(Control {
                role: text(sel!(accessibilityRole)), label: if title.is_empty() { label } else { title }, value: text(sel!(accessibilityValue)),
                x: at.origin.x + at.size.width / 2.0, y: tall - at.origin.y - at.size.height / 2.0,
            });
        }
        if depth < 24 && answers(sel!(accessibilityChildren)) {
            let children: Option<Retained<NSArray<AnyObject>>> = msg_send![node, accessibilityChildren];
            for child in children.iter().flat_map(|c| c.iter()) {
                walk(&child, window, tall, depth + 1, all);
            }
        }
    }
}

/// For self-tests: whether this process holds the system's "keep the display on" claim, as `pmset` sees it.
pub fn keeps_screen_on() -> bool {
    let said = std::process::Command::new("pmset").args(["-g", "assertions"]).output().map(|o| String::from_utf8_lossy(&o.stdout).into_owned()).unwrap_or_default();
    let mine = format!("pid {}(", std::process::id());
    said.lines().any(|l| l.contains(&mine) && l.contains("PreventUserIdleDisplaySleep"))
}

/// Nothing: the Mac under a self-test is a real one.
pub fn stand_in_desktop() {}

/// Says when a folder's contents change, or that the folder itself is gone. A thread waits for the system to tell it.
pub struct FolderEvents {
    queue: libc::c_int,
}

/// Any number; it's what the queue is told to stop with.
const STOP: usize = 1;

impl FolderEvents {
    pub fn new(folder: &Path, changed: impl Fn(bool) + Send + 'static) -> Option<FolderEvents> {
        let name = CString::new(folder.as_os_str().as_bytes()).ok()?;
        let event = |ident: usize, filter: i16, flags: u16, fflags: u32| libc::kevent {
            ident, filter, flags, fflags, data: 0, udata: std::ptr::null_mut(),
        };
        // SAFETY: plain calls on descriptors this owns; the thread closes both when it ends.
        let (fd, queue) = unsafe {
            let fd = libc::open(name.as_ptr(), libc::O_EVTONLY | libc::O_CLOEXEC);
            if fd < 0 {
                return None;
            }
            let queue = libc::kqueue();
            libc::fcntl(queue, libc::F_SETFD, libc::FD_CLOEXEC);
            let wanted = [
                event(fd as usize, libc::EVFILT_VNODE, libc::EV_ADD | libc::EV_CLEAR,
                    libc::NOTE_WRITE | libc::NOTE_DELETE | libc::NOTE_RENAME | libc::NOTE_REVOKE),
                event(STOP, libc::EVFILT_USER, libc::EV_ADD, 0),
            ];
            if queue < 0 || libc::kevent(queue, wanted.as_ptr(), 2, std::ptr::null_mut(), 0, std::ptr::null()) < 0 {
                libc::close(fd);
                libc::close(queue);
                return None;
            }
            (fd, queue)
        };
        std::thread::spawn(move || {
            loop {
                let mut got = event(0, 0, 0, 0);
                // SAFETY: room for one event, and it's told so.
                let count = unsafe { libc::kevent(queue, std::ptr::null(), 0, &mut got, 1, std::ptr::null()) };
                if count < 0 && std::io::Error::last_os_error().kind() == std::io::ErrorKind::Interrupted {
                    continue;
                }
                if count < 1 || got.filter == libc::EVFILT_USER {
                    break;
                }
                changed(got.fflags & (libc::NOTE_DELETE | libc::NOTE_RENAME | libc::NOTE_REVOKE) != 0);
            }
            // SAFETY: nothing else uses them once the thread is done; `Drop` only runs before that.
            unsafe {
                libc::close(fd);
                libc::close(queue);
            }
        });
        Some(FolderEvents { queue })
    }
}

impl Drop for FolderEvents {
    fn drop(&mut self) {
        let stop = libc::kevent {
            ident: STOP, filter: libc::EVFILT_USER, flags: 0, fflags: libc::NOTE_TRIGGER, data: 0, udata: std::ptr::null_mut(),
        };
        // SAFETY: tells the thread to end. It's still there: only this ends it.
        unsafe { libc::kevent(self.queue, &stop, 1, std::ptr::null_mut(), 0, std::ptr::null()) };
    }
}

fn url(path: &Path) -> Retained<NSURL> {
    NSURL::fileURLWithPath(&NSString::from_str(&path.to_string_lossy()))
}

/// Returns where it went.
pub fn trash(path: &Path) -> std::io::Result<PathBuf> {
    let mut landed: Option<Retained<NSURL>> = None;
    NSFileManager::defaultManager().trashItemAtURL_resultingItemURL_error(&url(path), Some(&mut landed))
        .map_err(|e| std::io::Error::other(e.localizedDescription().to_string()))?;
    Ok(landed.and_then(|u| u.path()).map(|p| p.to_string().into()).unwrap_or_default())
}

/// The apps that open this file, the usual one first.
pub fn openers(file: &Path) -> Vec<Opener> {
    let (workspace, file) = (NSWorkspace::sharedWorkspace(), url(file));
    let usual = workspace.URLForApplicationToOpenURL(&file).and_then(|u| u.path()).map(|p| p.to_string());
    let mut all: Vec<Opener> = workspace.URLsForApplicationsToOpenURL(&file).iter().filter_map(|app| {
        let path = app.path()?.to_string();
        let name = NSFileManager::defaultManager().displayNameAtPath(&NSString::from_str(&path)).to_string();
        Some(Opener { name: name.trim_end_matches(".app").into(), usual: Some(&path) == usual.as_ref(), id: path })
    }).collect();
    all.sort_by_key(|app| (!app.usual, Path::new(&app.id).file_name().map(|n| n.to_os_string())));
    all
}

pub fn open_with(file: &Path, opener: &Opener) {
    NSWorkspace::sharedWorkspace().openURLs_withApplicationAtURL_configuration_completionHandler(
        &NSArray::from_retained_slice(&[url(file)]), &url(Path::new(&opener.id)), &NSWorkspaceOpenConfiguration::configuration(), None);
}

pub const REVEAL: &str = "Reveal in Finder";

pub fn reveal(file: &Path) {
    NSWorkspace::sharedWorkspace().activateFileViewerSelectingURLs(&NSArray::from_retained_slice(&[url(file)]));
}

/// A sheet on the window. `done` gets what was picked, or nothing.
pub fn choose(window: &Window, what: Choose, done: impl FnOnce(Vec<PathBuf>) + 'static) {
    let (Some(main), Ok(RawWindowHandle::AppKit(handle))) = (MainThreadMarker::new(), window.window_handle().map(|h| h.as_raw())) else { return };
    // SAFETY: winit's handle points at its live NSView, and this is the main thread.
    let view: &NSView = unsafe { handle.ns_view.cast().as_ref() };
    let Some(window) = view.window() else { return };
    let panel = NSOpenPanel::openPanel(main);
    let books = what == Choose::Books;
    panel.setCanChooseFiles(books);
    panel.setCanChooseDirectories(!books);
    panel.setAllowsMultipleSelection(books);
    panel.setCanCreateDirectories(!books);
    panel.setMessage(Some(&NSString::from_str(what.message())));
    panel.setPrompt(Some(&NSString::from_str(what.button())));
    if books && let Some(epub) = UTType::typeWithIdentifier(&NSString::from_str("org.idpf.epub-container")) {
        panel.setAllowedContentTypes(&NSArray::from_retained_slice(&[epub]));
    }
    let (chosen, done) = (panel.clone(), Cell::new(Some(done)));
    let finished = RcBlock::new(move |answer: NSModalResponse| {
        let picked = if answer == NSModalResponseOK { chosen.URLs() } else { NSArray::new() };
        if let Some(done) = done.take() {
            done(picked.iter().filter_map(|u| u.path()).map(|p| p.to_string().into()).collect());
        }
    });
    panel.beginSheetModalForWindow_completionHandler(&window, &finished);
}

/// Brings the copy that's already running to the front.
pub fn show_other() {
    let Some(me) = NSBundle::mainBundle().bundleIdentifier() else { return };
    let mine = NSRunningApplication::currentApplication();
    if let Some(other) = NSRunningApplication::runningApplicationsWithBundleIdentifier(&me).iter().find(|app| **app != *mine) {
        other.activateWithOptions(NSApplicationActivationOptions::empty());
    }
}
