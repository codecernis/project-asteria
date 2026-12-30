//! What `mac.rs` does, on Linux: the kernel through libc, the desktop through D-Bus and X11. Nothing that talks to the
//! desktop may hold up a word, so it happens on a thread of its own, and no bus, portal or display means quietly nothing.

use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::ffi::{CString, OsStr, OsString};
use std::io::Write;
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
use std::os::unix::ffi::{OsStrExt, OsStringExt};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::rc::Rc;
use std::sync::atomic::{AtomicBool, AtomicI32, AtomicU64, Ordering};
use std::sync::mpsc;
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, Instant};

use slint::PlatformError;
use slint::winit_030::winit::dpi::PhysicalSize;
use slint::winit_030::winit::platform::wayland::WindowAttributesExtWayland;
use slint::winit_030::winit::raw_window_handle::{HasWindowHandle, RawWindowHandle};
use slint::winit_030::winit::window::{Window, WindowAttributes};
use x11rb::connection::Connection as _;
use x11rb::protocol::xfixes::ConnectionExt as _;
use x11rb::protocol::xproto::{self, ConnectionExt as _};
use x11rb::protocol::xtest::ConnectionExt as _;
use zbus::blocking::{Connection, MessageIterator, Proxy, connection};
use zbus::zvariant::{ObjectPath, OwnedObjectPath, OwnedValue, Value};

use super::{Choose, Frame, Opener};

/// The same as the Swift app's, so the menu entry and its icon carry over.
const APP_ID: &str = "io.github.codecernis.Asteria";

/// Seconds, on a clock that only ever goes forward and stops while the machine sleeps.
pub fn now() -> f64 {
    let mut time = libc::timespec { tv_sec: 0, tv_nsec: 0 };
    // SAFETY: it fills in the struct it's given.
    unsafe { libc::clock_gettime(libc::CLOCK_MONOTONIC, &mut time) };
    time.tv_sec as f64 + time.tv_nsec as f64 / 1e9
}

// The frame clock. Winit's redraw events would follow the screen more closely, but Slint owns the drawing and has one
// rendering notifier, which the self-tests use. So a thread sleeps to each point of a grid as far apart as the monitor's
// frames, on `now`'s clock, and asks the main loop to tick. The grid's phase isn't the screen's: a word can be up to one
// frame later than it could have been, but it never drifts. A Slint timer would do, but counts in whole milliseconds.

type Tick = Rc<dyn Fn(Frame)>;

thread_local! {
    static TICKS: RefCell<HashMap<u64, Tick>> = RefCell::default();
}

#[derive(Default)]
struct Beat {
    running: bool,
    gone: bool,
}

/// Calls back before each frame, saying when it will be on screen, but only while it's running.
pub struct Clock {
    beat: Arc<(Mutex<Beat>, Condvar)>,
    id: u64,
    running: Cell<bool>,
}

/// The first point of the grid after `time`.
fn after(time: f64, length: f64) -> f64 {
    ((time / length).floor() + 1.0) * length
}

fn sleep_until(time: f64) {
    let at = libc::timespec { tv_sec: time.floor() as libc::time_t, tv_nsec: (time.fract() * 1e9) as _ };
    // SAFETY: it only reads the time it's given; an interrupted sleep is simply asked for again.
    while unsafe { libc::clock_nanosleep(libc::CLOCK_MONOTONIC, libc::TIMER_ABSTIME, &at, std::ptr::null_mut()) } == libc::EINTR {}
}

/// Seconds a frame lasts, on the monitor the window is on now. 60 Hz if it won't say, as hidden screens don't.
fn frame_length(window: &Window) -> f64 {
    let monitor = window.current_monitor().or_else(|| window.available_monitors().next());
    let rate = monitor.and_then(|m| m.refresh_rate_millihertz()).filter(|&r| (20_000..=1_000_000).contains(&r));
    1000.0 / f64::from(rate.unwrap_or(60_000))
}

impl Clock {
    pub fn new(window: &Window, tick: impl Fn(Frame) + 'static) -> Option<Clock> {
        static NEXT: AtomicU64 = AtomicU64::new(0);
        let id = NEXT.fetch_add(1, Ordering::Relaxed);
        // Read once: a window moved to a screen with another rate keeps the old grid, which only changes how finely words
        // are placed, never how long they stay.
        let length = frame_length(window);
        let beat: Arc<(Mutex<Beat>, Condvar)> = Arc::default();
        let theirs = beat.clone();
        std::thread::Builder::new().name("frames".into()).spawn(move || {
            // A tick still waiting for the main loop: asking again would only pile them up.
            let asked = Arc::new(AtomicBool::new(false));
            let (state, changed) = &*theirs;
            loop {
                {
                    let mut beat = state.lock().unwrap_or_else(|e| e.into_inner());
                    while !beat.running && !beat.gone {
                        beat = changed.wait(beat).unwrap_or_else(|e| e.into_inner());
                    }
                    if beat.gone {
                        return;
                    }
                }
                sleep_until(after(now(), length));
                if !state.lock().is_ok_and(|b| b.running) || asked.swap(true, Ordering::SeqCst) {
                    continue;
                }
                let done = asked.clone();
                let posted = slint::invoke_from_event_loop(move || {
                    done.store(false, Ordering::SeqCst);
                    let tick = TICKS.with_borrow(|ticks| ticks.get(&id).cloned());
                    if let Some(tick) = tick {
                        // Reckoned here, not when the thread woke: a busy main loop must not be told of a frame that has gone.
                        tick(Frame { shown_at: after(now(), length), length });
                    }
                });
                if posted.is_err() {
                    asked.store(false, Ordering::SeqCst);
                }
            }
        }).ok()?;
        TICKS.with_borrow_mut(|ticks| ticks.insert(id, Rc::new(tick)));
        Some(Clock { beat, id, running: Cell::new(false) })
    }

    pub fn run(&self, on: bool) {
        if self.running.replace(on) != on {
            self.tell(|beat| beat.running = on);
        }
    }

    fn tell(&self, change: impl FnOnce(&mut Beat)) {
        let (state, changed) = &*self.beat;
        change(&mut state.lock().unwrap_or_else(|e| e.into_inner()));
        changed.notify_one();
    }
}

impl Drop for Clock {
    fn drop(&mut self) {
        self.tell(|beat| beat.gone = true);
        let _ = TICKS.try_with(|ticks| ticks.borrow_mut().remove(&self.id));
    }
}

/// Until it's moved. A Wayland program may hide the pointer only over its own window, and is told when it moves there.
pub fn hide_pointer(window: &Window) {
    static HIDDEN: AtomicBool = AtomicBool::new(false);
    if x11_id(window).is_none() {
        window.set_cursor_visible(false);
        return;
    }
    if HIDDEN.swap(true, Ordering::SeqCst) {
        return;
    }
    std::thread::spawn(|| {
        let _ = hide_until_moved();
        HIDDEN.store(false, Ordering::SeqCst);
    });
}

pub fn pointer_moved(window: &Window) {
    if x11_id(window).is_none() {
        window.set_cursor_visible(true);
    }
}

/// The server shows it again by itself if this program ends first.
fn hide_until_moved() -> Option<()> {
    let (x, screen) = x11rb::connect(None).ok()?;
    let root = x.setup().roots.get(screen)?.root;
    x.xfixes_query_version(5, 0).ok()?.reply().ok()?;
    let at = |x: &x11rb::rust_connection::RustConnection| x.query_pointer(root).ok()?.reply().ok().map(|p| (p.root_x, p.root_y));
    let began = at(&x)?;
    x.xfixes_hide_cursor(root).ok()?.check().ok()?;
    while at(&x) == Some(began) {
        std::thread::sleep(Duration::from_millis(100));
    }
    x.xfixes_show_cursor(root).ok()?.check().ok()
}

fn session() -> Option<Connection> {
    // A desktop service that hangs gives up its thread rather than keeping it for good.
    connection::Builder::session().ok()?.method_timeout(Duration::from_secs(10)).build().ok()
}

fn portal<'a>(bus: &Connection, interface: &'a str) -> Option<Proxy<'a>> {
    Proxy::new(bus, "org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop", interface).ok()
}

pub fn reduces_motion() -> bool {
    static LAST: Mutex<Option<(Instant, bool)>> = Mutex::new(None);
    let kept = |answer| *LAST.lock().unwrap_or_else(|e| e.into_inner()) = Some((Instant::now(), answer));
    let last = *LAST.lock().unwrap_or_else(|e| e.into_inner());
    if let Some((when, answer)) = last && when.elapsed() < Duration::from_secs(5) {
        return answer;
    }
    // Marked as asked before asking, so a hanging portal gets one thread every few seconds and no more.
    kept(last.is_some_and(|l| l.1));
    let (say, hear) = mpsc::channel();
    std::thread::spawn(move || {
        let answer = asks_for_less_motion().unwrap_or(false);
        *LAST.lock().unwrap_or_else(|e| e.into_inner()) = Some((Instant::now(), answer));
        let _ = say.send(answer);
    });
    // The first time it's worth a moment's wait; after that the old answer serves while a new one is fetched.
    match last {
        Some((_, old)) => old,
        None => hear.recv_timeout(Duration::from_millis(300)).unwrap_or(false),
    }
}

/// The desktop's own setting: through the portal, or from `gsettings` where there's none. `None` if neither knows.
fn asks_for_less_motion() -> Option<bool> {
    let settings = session().and_then(|bus| portal(&bus, "org.freedesktop.portal.Settings"));
    let read = |namespace: &str, key: &str| -> Option<Value<'static>> {
        let settings = settings.as_ref()?;
        let value = settings.call::<_, _, OwnedValue>("ReadOne", &(namespace, key)).or_else(|_| settings.call("Read", &(namespace, key))).ok()?;
        // The older `Read` wraps the value once more than `ReadOne` does.
        Some(match Value::from(value) {
            Value::Value(inner) => *inner,
            other => other,
        })
    };
    if let Some(Value::U32(reduced)) = read("org.freedesktop.appearance", "reduced-motion") && reduced == 1 {
        return Some(true);
    }
    if let Some(Value::Bool(animates)) = read("org.gnome.desktop.interface", "enable-animations") {
        return Some(!animates);
    }
    let out = Command::new("gsettings").args(["get", "org.gnome.desktop.interface", "enable-animations"]).stderr(Stdio::null()).output().ok()?;
    match String::from_utf8_lossy(&out.stdout).trim() {
        "true" => Some(false),
        "false" => Some(true),
        _ => None,
    }
}

/// The screen stays on for as long as this is held: dropping it wakes the thread that holds the desktop's promise.
pub struct Awake(#[expect(dead_code)] mpsc::Sender<()>);

pub fn stay_awake() -> Option<Awake> {
    let (held, released) = mpsc::channel::<()>();
    std::thread::spawn(move || {
        // The promise also ends if the connection closes, so both live until the release.
        let Some(bus) = session() else { return };
        let _ = inhibit(&bus, &released);
    });
    Some(Awake(held))
}

/// The portal where there is one, else the older screen saver call that most desktops still answer.
fn inhibit(bus: &Connection, released: &mpsc::Receiver<()>) -> Option<()> {
    let reason = "Reading";
    if let Some(inhibitor) = portal(bus, "org.freedesktop.portal.Inhibit") {
        let options = HashMap::from([("reason", Value::from(reason))]);
        // 8 is "don't go idle", which is what blanks the screen.
        if let Ok(request) = inhibitor.call::<_, _, OwnedObjectPath>("Inhibit", &("", 8u32, options)) {
            let _ = released.recv();
            let request = Proxy::new(bus, "org.freedesktop.portal.Desktop", request, "org.freedesktop.portal.Request").ok()?;
            return request.call::<_, _, ()>("Close", &()).ok();
        }
    }
    let saver = Proxy::new(bus, "org.freedesktop.ScreenSaver", "/org/freedesktop/ScreenSaver", "org.freedesktop.ScreenSaver").ok()?;
    let cookie: u32 = saver.call("Inhibit", &("Asteria", reason)).ok()?;
    let _ = released.recv();
    saver.call("UnInhibit", &cookie).ok()
}

pub fn start(renderer: &str) -> Result<(), PlatformError> {
    slint::BackendSelector::new()
        .backend_name("winit".into())
        .renderer_name(renderer.into())
        .with_winit_window_attributes_hook(window_attributes)
        .select()
}

/// The desktop's own title bar. The names tie the window to its menu entry and icon.
fn window_attributes(attributes: WindowAttributes) -> WindowAttributes {
    WindowAttributesExtWayland::with_name(attributes, APP_ID, "asteria").with_resizable(!crate::selftest::requested())
}

/// Nothing: the desktop places windows, and a Wayland program can't even ask where it is.
pub fn remember_place(_: &Window) {}

/// The signal handler's way out: a number written to this wakes a thread that may do what a handler may not.
static ASKED_TO_GO: AtomicI32 = AtomicI32::new(-1);
static ASKED_ONCE: AtomicBool = AtomicBool::new(false);

extern "C" fn told_to_go(signal: libc::c_int) {
    // SAFETY: only calls that a signal handler may make.
    unsafe {
        if ASKED_ONCE.swap(true, Ordering::SeqCst) {
            // Asked again: whatever the app thinks, it goes.
            libc::signal(signal, libc::SIG_DFL);
            libc::raise(signal);
        } else {
            let one = 1u64;
            libc::write(ASKED_TO_GO.load(Ordering::SeqCst), (&raw const one).cast(), 8);
        }
    }
}

thread_local! {
    static MAY_LEAVE: RefCell<Option<Box<dyn Fn() -> bool>>> = RefCell::default();
}

/// Being told to end (a log-out, a shutdown, Ctrl+C) never gets as far as the end of `main` by itself, so the app is asked
/// here whether it may go, and this has to leave everything saved.
pub fn on_leave(may: impl Fn() -> bool + 'static) {
    MAY_LEAVE.set(Some(Box::new(may)));
    // SAFETY: a new descriptor, checked, and kept for as long as the program runs.
    let wake = unsafe { libc::eventfd(0, libc::EFD_CLOEXEC) };
    if wake < 0 {
        return;
    }
    ASKED_TO_GO.store(wake, Ordering::SeqCst);
    std::thread::spawn(move || {
        let mut count = 0u64;
        // SAFETY: eight bytes into a number of that size.
        while unsafe { libc::read(wake, (&raw mut count).cast(), 8) } == 8 || std::io::Error::last_os_error().kind() == std::io::ErrorKind::Interrupted {
            let _ = slint::invoke_from_event_loop(|| {
                if MAY_LEAVE.with_borrow(|may| may.as_ref().is_none_or(|may| may())) {
                    let _ = slint::quit_event_loop();
                }
            });
        }
    });
    for signal in [libc::SIGTERM, libc::SIGINT, libc::SIGHUP] {
        // SAFETY: a zeroed `sigaction` is valid, and the handler has the shape asked for. A handler, unlike a blocked
        // signal, isn't passed on to the programs this one starts.
        unsafe {
            let mut was: libc::sigaction = std::mem::zeroed();
            libc::sigaction(signal, std::ptr::null(), &mut was);
            // `nohup` and the like asked for it to be ignored.
            if was.sa_sigaction == libc::SIG_IGN {
                continue;
            }
            let mut act: libc::sigaction = std::mem::zeroed();
            act.sa_sigaction = told_to_go as *const () as libc::sighandler_t;
            act.sa_flags = libc::SA_RESTART;
            libc::sigaction(signal, &act, std::ptr::null_mut());
        }
    }
}

thread_local! {
    static SLEPT: RefCell<Option<Rc<dyn Fn()>>> = RefCell::default();
}

/// Told by whichever says it first: the desktop's screen saver going on, or the machine about to sleep.
pub fn on_screen_sleep(act: impl Fn() + 'static) {
    SLEPT.set(Some(Rc::new(act)));
    let hear = |system: bool, interface: &'static str, member: &'static str| {
        std::thread::spawn(move || {
            let bus = if system { Connection::system() } else { Connection::session() }.ok()?;
            let rule = zbus::MatchRule::builder().msg_type(zbus::message::Type::Signal).interface(interface).ok()?.member(member).ok()?.build();
            for message in MessageIterator::for_match_rule(rule, &bus, None).ok()?.flatten() {
                // Both say true on the way down and false on the way back.
                if message.body().deserialize::<bool>() == Ok(true) {
                    let _ = slint::invoke_from_event_loop(|| {
                        let act = SLEPT.with_borrow(Clone::clone);
                        if let Some(act) = act {
                            act();
                        }
                    });
                }
            }
            Some(())
        });
    };
    hear(false, "org.freedesktop.ScreenSaver", "ActiveChanged");
    hear(false, "org.gnome.ScreenSaver", "ActiveChanged");
    hear(true, "org.freedesktop.login1.Manager", "PrepareForSleep");
}

/// Seconds since the kernel started this process, to a hundredth: the launch test's clock.
pub fn since_start() -> f64 {
    let stat = std::fs::read_to_string("/proc/self/stat").unwrap_or_default();
    // The program's name is in brackets and may hold spaces; the start time is the 20th number after it.
    let ticks = stat.rsplit_once(')').and_then(|(_, rest)| rest.split_whitespace().nth(19)?.parse::<f64>().ok());
    let mut time = libc::timespec { tv_sec: 0, tv_nsec: 0 };
    // SAFETY: both only fill in or return numbers.
    let each = unsafe {
        libc::clock_gettime(libc::CLOCK_BOOTTIME, &mut time);
        libc::sysconf(libc::_SC_CLK_TCK) as f64
    };
    ticks.map_or(f64::NAN, |ticks| time.tv_sec as f64 + time.tv_nsec as f64 / 1e9 - ticks / each)
}

/// What's this program's alone, in MB: not the libraries it shares with others.
pub fn footprint() -> f64 {
    let status = std::fs::read_to_string("/proc/self/status").unwrap_or_default();
    let kb = |name: &str| -> f64 {
        status.lines().find_map(|line| line.strip_prefix(name)?.split_whitespace().next()?.parse().ok()).unwrap_or(0.0)
    };
    (kb("RssAnon:") + kb("VmSwap:")) / 1024.0
}

/// The X key code for one of the Mac's, which is what self-tests speak, or for the letter typed.
fn x_key(code: u16, typed: &str) -> Option<u8> {
    Some(match code {
        49 => 65,
        36 => 36,
        53 => 9,
        48 => 23,
        51 => 22,
        117 => 119,
        123 => 113,
        124 => 114,
        125 => 116,
        126 => 111,
        _ => match typed.chars().next()?.to_ascii_lowercase() {
            ' ' => 65,
            'q' => 24, 'w' => 25, 'e' => 26, 'r' => 27, 't' => 28, 'y' => 29, 'u' => 30, 'i' => 31, 'o' => 32, 'p' => 33,
            '[' => 34, ']' => 35, 'a' => 38, 's' => 39, 'd' => 40, 'f' => 41, 'g' => 42, 'h' => 43, 'j' => 44, 'k' => 45, 'l' => 46,
            'z' => 52, 'x' => 53, 'c' => 54, 'v' => 55, 'b' => 56, 'n' => 57, 'm' => 58, ',' => 59, '.' => 60,
            '1' => 10, '2' => 11, '3' => 12, '4' => 13, '5' => 14, '6' => 15, '7' => 16, '8' => 17, '9' => 18, '0' => 19,
            '-' => 20, '=' | '+' => 21,
            _ => return None,
        },
    })
}

/// What a posted key says about itself besides which key it is.
#[derive(Clone, Copy, Debug, Default)]
pub struct Held {
    pub command: bool,
    pub shift: bool,
    /// Sent by the system because the key is still down.
    pub repeat: bool,
}

/// For self-tests: a key pressed through the X server, so it arrives as a real one does. On Wayland it goes to the X screen
/// that holds the compositor (`DISPLAY`); a compositor with no screen of its own can't be typed at from outside.
pub fn post_key(window: &Window, down: bool, code: u16, typed: &str, command: bool) {
    post_key_with(window, down, code, typed, Held { command, ..Held::default() });
}

/// `command` is Ctrl here. X has no way to say a press is a repeat: a second press of a key that's down is all there is.
pub fn post_key_with(window: &Window, down: bool, code: u16, typed: &str, held: Held) {
    let _ = type_key(x11_id(window), down, x_key(code, typed), held);
}

/// For self-tests: Ctrl with a key, down and up, named by the Mac's code for the key.
pub fn post_command(code: u16) {
    let typed = match code {
        12 => "q",
        13 => "w",
        31 => "o",
        43 => ",",
        _ => "",
    };
    for down in [true, false] {
        let _ = type_key(None, down, x_key(code, typed), Held { command: true, ..Held::default() });
    }
}

fn x11_id(window: &Window) -> Option<u32> {
    match window.window_handle().ok()?.as_raw() {
        RawWindowHandle::Xlib(x) => u32::try_from(x.window).ok(),
        RawWindowHandle::Xcb(x) => Some(x.window.get()),
        _ => None,
    }
}

fn testing() -> Option<(x11rb::rust_connection::RustConnection, u32)> {
    let (x, screen) = x11rb::connect(None).ok()?;
    let root = x.setup().roots.get(screen)?.root;
    x.xtest_get_version(2, 2).ok()?.reply().ok()?;
    Some((x, root))
}

fn type_key(window: Option<u32>, down: bool, key: Option<u8>, held: Held) -> Option<()> {
    let key = key?;
    let (x, root) = testing()?;
    // With no window manager on a test screen, nothing else gives the window the keyboard.
    if let Some(window) = window {
        x.set_input_focus(xproto::InputFocus::PARENT, window, x11rb::CURRENT_TIME).ok()?.check().ok()?;
    }
    let kind = if down { xproto::KEY_PRESS_EVENT } else { xproto::KEY_RELEASE_EVENT };
    let send = |key: u8| x.xtest_fake_input(kind, key, x11rb::CURRENT_TIME, root, 0, 0, 0).ok()?.check().ok();
    // Ctrl and Shift go down before the key and come up after it.
    let with = [(held.command, 37u8), (held.shift, 50)].into_iter().filter_map(|(on, key)| on.then_some(key));
    if down {
        with.clone().try_for_each(send)?;
    }
    send(key)?;
    if !down {
        with.clone().try_for_each(send)?;
    }
    x.flush().ok()
}

/// What a self-test does with the mouse.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mouse {
    Down,
    Drag,
    Up,
}

/// For self-tests: the left button through the X server. `x` and `y` are points from the top left of the page. On Wayland the
/// window is taken to fill the compositor's screen from its corner, as the test screens have it.
pub fn post_mouse(window: &Window, what: Mouse, x: f64, y: f64) {
    let _ = point(x11_id(window), what, (x * window.scale_factor()) as i16, (y * window.scale_factor()) as i16);
}

fn point(window: Option<u32>, what: Mouse, x: i16, y: i16) -> Option<()> {
    let (server, root) = testing()?;
    let (left, top) = match window {
        Some(window) => {
            let at = server.translate_coordinates(window, root, 0, 0).ok()?.reply().ok()?;
            (at.dst_x, at.dst_y)
        }
        None => (0, 0),
    };
    let send = |kind: u8, detail: u8| server.xtest_fake_input(kind, detail, x11rb::CURRENT_TIME, root, left + x, top + y, 0).ok()?.check().ok();
    send(xproto::MOTION_NOTIFY_EVENT, 0)?;
    match what {
        Mouse::Down => send(xproto::BUTTON_PRESS_EVENT, 1)?,
        Mouse::Up => send(xproto::BUTTON_RELEASE_EVENT, 1)?,
        Mouse::Drag => {}
    }
    server.flush().ok()
}

/// For self-tests: a turn of the wheel over the middle of the window. X has only whole notches, each of which scrolls
/// 60 points here, so `by` is rounded to them.
pub fn post_wheel(window: &Window, by: i32) {
    let _ = turn(x11_id(window), window.inner_size(), by);
}

fn turn(window: Option<u32>, size: PhysicalSize<u32>, by: i32) -> Option<()> {
    let (server, root) = testing()?;
    let (left, top) = match window {
        Some(window) => {
            let at = server.translate_coordinates(window, root, 0, 0).ok()?.reply().ok()?;
            (at.dst_x, at.dst_y)
        }
        None => (0, 0),
    };
    let send = |kind: u8, detail: u8| server.xtest_fake_input(kind, detail, x11rb::CURRENT_TIME, root, left + (size.width / 2) as i16, top + (size.height / 2) as i16, 0).ok()?.check().ok();
    send(xproto::MOTION_NOTIFY_EVENT, 0)?;
    // Buttons 4 and 5 are the wheel, up and down.
    let button = if by > 0 { 4 } else { 5 };
    for _ in 0..(by.unsigned_abs() + 30) / 60 {
        send(xproto::BUTTON_PRESS_EVENT, button)?;
        send(xproto::BUTTON_RELEASE_EVENT, button)?;
    }
    server.flush().ok()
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

/// For self-tests: everything the window tells a screen reader about, so a click can land on a button by its name. The tree
/// is on a bus of its own (AT-SPI), where this asks for it as a screen reader would. The first call only turns it on.
pub fn controls(window: &Window) -> Vec<Control> {
    thread_local! {
        static READERS_BUS: std::cell::OnceCell<Option<Connection>> = const { std::cell::OnceCell::new() };
    }
    READERS_BUS.with(|bus| bus.get_or_init(readers_bus).as_ref().and_then(|bus| spoken(bus, window)).unwrap_or_default())
}

fn readers_bus() -> Option<Connection> {
    let session = session()?;
    let status = Proxy::new(&session, "org.a11y.Bus", "/org/a11y/bus", "org.a11y.Status").ok()?;
    status.set_property("IsEnabled", true).ok()?;
    let address: String = Proxy::new(&session, "org.a11y.Bus", "/org/a11y/bus", "org.a11y.Bus").ok()?.call("GetAddress", &()).ok()?;
    connection::Builder::address(address.as_str()).ok()?.method_timeout(Duration::from_secs(2)).build().ok()
}

/// Something in the tree: whose it is on the bus, and where.
type Spoken = (String, OwnedObjectPath);

fn spoken(bus: &Connection, window: &Window) -> Option<Vec<Control>> {
    let desktop = ("org.a11y.atspi.Registry".to_string(), OwnedObjectPath::try_from("/org/a11y/atspi/accessible/root").ok()?);
    let mut frames: Vec<Spoken> = children(bus, &desktop)?.iter().filter_map(|app| children(bus, app)).flatten().collect();
    // Two windows are told apart by which is in front, or if neither is, by their size: X11 won't say a window's title back.
    if frames.len() > 1 {
        let size = window.inner_size();
        let this_size = |frame: &Spoken| extents(bus, frame).is_some_and(|(_, _, w, h)| (w - size.width as i32).abs() <= 2 && (h - size.height as i32).abs() <= 2);
        let in_front = |frame: &Spoken| {
            let states: Option<Vec<u32>> = Proxy::new(bus, frame.0.as_str(), &frame.1, "org.a11y.atspi.Accessible").ok().and_then(|a| a.call("GetState", &()).ok());
            // The second state is "active".
            states.is_some_and(|s| s.first().is_some_and(|s| s & 2 != 0))
        };
        if frames.iter().filter(|frame| in_front(frame) == window.has_focus()).count() == 1 {
            frames.retain(|frame| in_front(frame) == window.has_focus());
        } else {
            frames.retain(this_size);
        }
    }
    let (mut all, mut left) = (Vec::new(), vec![frames.into_iter().next()?]);
    while let Some(node) = left.pop() {
        let ask = Proxy::new(bus, node.0.as_str(), &node.1, "org.a11y.atspi.Accessible").ok()?;
        if let Some((x, y, w, h)) = extents(bus, &node) {
            let role: u32 = ask.call("GetRole", &()).unwrap_or_default();
            let middle = |from: i32, long: i32| (f64::from(from) + f64::from(long) / 2.0) / window.scale_factor();
            all.push(Control {
                // The one role a test asks about, by the name the Mac gives it. 29 is a label.
                role: if role == 29 { "AXStaticText".into() } else { role.to_string() },
                label: ask.get_property("Name").unwrap_or_default(), value: String::new(), x: middle(x, w), y: middle(y, h),
            });
        }
        left.extend(children(bus, &node).unwrap_or_default().into_iter().rev());
    }
    Some(all)
}

fn children(bus: &Connection, of: &Spoken) -> Option<Vec<Spoken>> {
    Proxy::new(bus, of.0.as_str(), &of.1, "org.a11y.atspi.Accessible").ok()?.call("GetChildren", &()).ok()
}

/// Left, top, width and height in pixels, from the window's own corner.
fn extents(bus: &Connection, of: &Spoken) -> Option<(i32, i32, i32, i32)> {
    let ((x, y, w, h),): ((i32, i32, i32, i32),) = Proxy::new(bus, of.0.as_str(), &of.1, "org.a11y.atspi.Component").ok()?.call("GetExtents", &(1u32,)).ok()?;
    Some((x, y, w, h))
}

/// How many times the stand-in below has been asked to keep the screen on, less the times it's been let go.
static KEPT_ON: AtomicI32 = AtomicI32::new(0);

struct StandInSaver;

#[zbus::interface(name = "org.freedesktop.ScreenSaver")]
impl StandInSaver {
    fn inhibit(&self, _app: String, _reason: String) -> u32 {
        KEPT_ON.fetch_add(1, Ordering::SeqCst) as u32 + 1
    }
    fn un_inhibit(&self, _cookie: u32) {
        KEPT_ON.fetch_sub(1, Ordering::SeqCst);
    }
}

/// For self-tests: a screen nobody sees has no screen saver to ask, so this answers for one. A real desktop's keeps its name.
pub fn stand_in_desktop() {
    static SAVER: Mutex<Option<Connection>> = Mutex::new(None);
    let mut saver = SAVER.lock().unwrap_or_else(|e| e.into_inner());
    if saver.is_none() {
        let serve = || connection::Builder::session()?.serve_at("/org/freedesktop/ScreenSaver", StandInSaver)?.name("org.freedesktop.ScreenSaver")?.build();
        *saver = serve().ok();
    }
}

/// For self-tests: whether the desktop is keeping the screen on for this program.
pub fn keeps_screen_on() -> bool {
    KEPT_ON.load(Ordering::SeqCst) > 0
}

/// Says when a folder's contents change, or that the folder itself is gone. A thread waits for the kernel to tell it.
pub struct FolderEvents {
    stop: Arc<OwnedFd>,
}

/// Names added, taken or finished being written. A file that only grows is the watcher's business to look at again.
const CHANGES: u32 = libc::IN_CREATE | libc::IN_DELETE | libc::IN_MOVED_FROM | libc::IN_MOVED_TO | libc::IN_CLOSE_WRITE;
const GONE: u32 = libc::IN_DELETE_SELF | libc::IN_MOVE_SELF | libc::IN_UNMOUNT | libc::IN_IGNORED;

/// The kernel's events as a list of their masks: each is a fixed head and then a name of the length it says.
fn masks(mut bytes: &[u8]) -> impl Iterator<Item = u32> + '_ {
    std::iter::from_fn(move || {
        let head = std::mem::size_of::<libc::inotify_event>();
        let word = |at: usize| Some(u32::from_ne_bytes(bytes.get(at..at + 4)?.try_into().ok()?));
        let (mask, length) = (word(4)?, word(12)? as usize);
        bytes = bytes.get(head + length..).unwrap_or_default();
        Some(mask)
    })
}

impl FolderEvents {
    pub fn new(folder: &Path, changed: impl Fn(bool) + Send + 'static) -> Option<FolderEvents> {
        let name = CString::new(folder.as_os_str().as_bytes()).ok()?;
        // SAFETY: each descriptor is checked and then owned, so it's closed exactly once; `name` ends in a zero byte.
        let (watch, stop) = unsafe {
            let watch = libc::inotify_init1(libc::IN_CLOEXEC);
            if watch < 0 {
                return None;
            }
            let watch = OwnedFd::from_raw_fd(watch);
            let stop = libc::eventfd(0, libc::EFD_CLOEXEC);
            if stop < 0 {
                return None;
            }
            let stop = OwnedFd::from_raw_fd(stop);
            if libc::inotify_add_watch(watch.as_raw_fd(), name.as_ptr(), CHANGES | GONE | libc::IN_ONLYDIR) < 0 {
                return None;
            }
            (watch, Arc::new(stop))
        };
        let theirs = stop.clone();
        std::thread::spawn(move || {
            let mut bytes = [0u8; 4096];
            loop {
                let mut wait = [watch.as_raw_fd(), theirs.as_raw_fd()].map(|fd| libc::pollfd { fd, events: libc::POLLIN, revents: 0 });
                // SAFETY: two entries, and it's told so.
                let ready = unsafe { libc::poll(wait.as_mut_ptr(), 2, -1) };
                if ready < 0 && std::io::Error::last_os_error().kind() == std::io::ErrorKind::Interrupted {
                    continue;
                }
                if ready < 0 || wait[1].revents != 0 {
                    break;
                }
                // SAFETY: it writes no more than the buffer's length.
                let read = unsafe { libc::read(watch.as_raw_fd(), bytes.as_mut_ptr().cast(), bytes.len()) };
                let Ok(read) = usize::try_from(read) else { break };
                let all = masks(&bytes[..read]).fold(0, |all, mask| all | mask);
                if all != 0 {
                    changed(all & GONE != 0);
                }
            }
        });
        Some(FolderEvents { stop })
    }
}

impl Drop for FolderEvents {
    fn drop(&mut self) {
        let one = 1u64;
        // SAFETY: eight bytes from a number that lives through the call; it tells the thread to end.
        unsafe { libc::write(self.stop.as_raw_fd(), (&raw const one).cast(), 8) };
    }
}

fn home() -> PathBuf {
    std::env::home_dir().unwrap_or_default()
}

/// An XDG folder, where a relative value counts as none.
fn xdg(name: &str, otherwise: &str) -> PathBuf {
    std::env::var_os(name).map(PathBuf::from).filter(|d| d.is_absolute()).unwrap_or_else(|| home().join(otherwise))
}

fn percent(bytes: &[u8]) -> String {
    bytes.iter().map(|&b| {
        if b.is_ascii_alphanumeric() || b"-_.~/".contains(&b) { char::from(b).to_string() } else { format!("%{b:02X}") }
    }).collect()
}

/// The path a `file://` URI names.
fn from_uri(uri: &str) -> Option<PathBuf> {
    let rest = uri.strip_prefix("file://")?;
    // Anything before the first slash is a host name.
    let mut bytes = rest.get(rest.find('/')?..)?.bytes();
    let mut path = Vec::new();
    while let Some(b) = bytes.next() {
        if b == b'%' {
            let hex = [bytes.next()?, bytes.next()?];
            path.push(u8::from_str_radix(std::str::from_utf8(&hex).ok()?, 16).ok()?);
        } else {
            path.push(b);
        }
    }
    Some(OsString::from_vec(path).into())
}

fn uri(path: &Path) -> String {
    format!("file://{}", percent(path.as_os_str().as_bytes()))
}

/// Into the home Trash, as the freedesktop.org standard lays it out. Returns where it went.
pub fn trash(path: &Path) -> std::io::Result<PathBuf> {
    trash_into(&xdg("XDG_DATA_HOME", ".local/share").join("Trash"), path)
}

fn trash_into(trash: &Path, path: &Path) -> std::io::Result<PathBuf> {
    use std::io::{Error, ErrorKind};
    use std::os::unix::fs::DirBuilderExt;
    // The folder it's in is followed through any links; the thing itself isn't, so a link goes and its target stays.
    let name = path.file_name().ok_or_else(|| Error::other("That can't go to the Trash."))?;
    let from = path.parent().filter(|p| !p.as_os_str().is_empty()).unwrap_or(Path::new(".")).canonicalize()?.join(name);
    from.symlink_metadata()?;
    let (files, info) = (trash.join("files"), trash.join("info"));
    for folder in [&files, &info] {
        std::fs::DirBuilder::new().recursive(true).mode(0o700).create(folder)?;
    }
    let record = format!("[Trash Info]\nPath={}\nDeletionDate={}\n", percent(from.as_os_str().as_bytes()), deletion_date());
    for n in 1..10_000 {
        let mut as_name = name.to_os_string();
        if n > 1 {
            as_name.push(format!(".{n}"));
        }
        let mut note = as_name.clone();
        note.push(".trashinfo");
        let note = info.join(note);
        // Making the note first, and only if it's new, is what claims the name.
        let mut file = match std::fs::OpenOptions::new().write(true).create_new(true).open(&note) {
            Ok(file) => file,
            Err(error) if error.kind() == ErrorKind::AlreadyExists => continue,
            Err(error) => return Err(error),
        };
        let to = files.join(&as_name);
        if to.symlink_metadata().is_ok() {
            let _ = std::fs::remove_file(&note);
            continue;
        }
        let moved = file.write_all(record.as_bytes()).and_then(|()| std::fs::rename(&from, &to));
        return moved.map(|()| to).map_err(|error| {
            let _ = std::fs::remove_file(&note);
            if error.kind() == ErrorKind::CrossesDevices {
                Error::other("It's on a different drive from your Trash, so it can't be moved there. Nothing was deleted.")
            } else {
                error
            }
        });
    }
    Err(Error::other("The Trash is too full of things with this name."))
}

/// Local time, as the standard wants it: 2026-12-30T13:59:00.
fn deletion_date() -> String {
    // SAFETY: `localtime_r` only writes to the `tm` it's given, and a zeroed one is valid.
    let t = unsafe {
        let now = libc::time(std::ptr::null_mut());
        let mut t: libc::tm = std::mem::zeroed();
        libc::localtime_r(&now, &mut t);
        t
    };
    format!("{}-{:02}-{:02}T{:02}:{:02}:{:02}", t.tm_year + 1900, t.tm_mon + 1, t.tm_mday, t.tm_hour, t.tm_min, t.tm_sec)
}

/// What a `.desktop` file or a `mimeapps.list` says in one of its groups, as written.
fn group<'a>(text: &'a str, wanted: &'a str) -> impl Iterator<Item = (&'a str, &'a str)> {
    let mut inside = false;
    text.lines().filter_map(move |line| {
        let line = line.trim();
        if let Some(name) = line.strip_prefix('[') {
            inside = name.strip_suffix(']') == Some(wanted);
            return None;
        }
        let (key, value) = line.split_once('=')?;
        inside.then(|| (key.trim(), value.trim()))
    })
}

/// The escapes any value in these files may carry.
fn unescape(value: &str) -> String {
    let mut out = String::new();
    let mut chars = value.chars();
    while let Some(c) = chars.next() {
        if c != '\\' {
            out.push(c);
            continue;
        }
        match chars.next() {
            Some('s') => out.push(' '),
            Some('n') => out.push('\n'),
            Some('t') => out.push('\t'),
            Some('r') => out.push('\r'),
            Some('\\') => out.push('\\'),
            Some(other) => out.extend(['\\', other]),
            None => out.push('\\'),
        }
    }
    out
}

/// An `Exec` line as the arguments to run, with the file where it asks for one, or at the end if it never does.
fn command_line(exec: &str, file: &Path, name: &str, entry: &Path) -> Vec<OsString> {
    let mut words: Vec<(String, bool)> = Vec::new();
    let text = unescape(exec);
    let mut chars = text.chars().peekable();
    while let Some(c) = chars.next() {
        if c == ' ' {
            continue;
        }
        let (mut word, quoted) = (String::new(), c == '"');
        if quoted {
            while let Some(c) = chars.next().filter(|&c| c != '"') {
                word.push(if c == '\\' { chars.next().unwrap_or('\\') } else { c });
            }
        } else {
            word.push(c);
            while let Some(c) = chars.next_if(|&c| c != ' ') {
                word.push(c);
            }
        }
        words.push((word, quoted));
    }
    let mut out: Vec<OsString> = Vec::new();
    let mut placed = false;
    for (word, quoted) in words {
        match word.as_str() {
            "%f" | "%F" | "%u" | "%U" if !quoted => {
                placed = true;
                out.push(file.into());
            }
            "%i" if !quoted => {}
            "%c" if !quoted => out.push(name.into()),
            "%k" if !quoted => out.push(entry.into()),
            _ => out.push(word.replace("%%", "%").into()),
        }
    }
    if !placed {
        out.push(file.into());
    }
    out
}

struct Entry {
    name: String,
    exec: String,
    types: Vec<String>,
}

/// A program's entry, if it's one that can be offered: shown, not for a terminal, and installed.
fn entry(text: &str, language: &str) -> Option<Entry> {
    let fields: HashMap<&str, &str> = group(text, "Desktop Entry").collect();
    let yes = |key: &str| fields.get(key) == Some(&"true");
    if fields.get("Type") != Some(&"Application") || yes("Hidden") || yes("NoDisplay") || yes("Terminal") {
        return None;
    }
    let present = |program: &str| {
        let path = Path::new(program);
        if path.is_absolute() {
            path.exists()
        } else {
            std::env::var_os("PATH").is_some_and(|all| std::env::split_paths(&all).any(|folder| folder.join(path).is_file()))
        }
    };
    if fields.get("TryExec").is_some_and(|program| !present(program)) {
        return None;
    }
    let short = language.split(['.', '@']).next().unwrap_or_default();
    let name = [short, short.split('_').next().unwrap_or_default()].iter()
        .find_map(|l| fields.get(format!("Name[{l}]").as_str())).or_else(|| fields.get("Name"))?;
    Some(Entry {
        name: unescape(name),
        exec: fields.get("Exec")?.to_string(),
        types: fields.get("MimeType").map_or_else(Vec::new, |t| t.split(';').filter(|t| !t.is_empty()).map(Into::into).collect()),
    })
}

fn language() -> String {
    ["LC_ALL", "LC_MESSAGES", "LANG"].iter().filter_map(|v| std::env::var(v).ok()).find(|v| !v.is_empty()).unwrap_or_default()
}

/// Where programs' entries live, the person's own first.
fn data_folders() -> Vec<PathBuf> {
    let system = std::env::var_os("XDG_DATA_DIRS").filter(|d| !d.is_empty()).unwrap_or_else(|| "/usr/local/share:/usr/share".into());
    std::iter::once(xdg("XDG_DATA_HOME", ".local/share")).chain(std::env::split_paths(&system)).collect()
}

/// Every entry by its name, such as `org.gnome.Books.desktop`; the first folder that has a name wins.
fn desktop_files(folders: &[PathBuf]) -> HashMap<String, PathBuf> {
    fn walk(folder: &Path, prefix: &str, depth: u8, found: &mut HashMap<String, PathBuf>) {
        for file in std::fs::read_dir(folder).into_iter().flatten().flatten() {
            let (path, name) = (file.path(), format!("{prefix}{}", file.file_name().to_string_lossy()));
            if path.is_dir() {
                if depth < 3 {
                    walk(&path, &format!("{name}-"), depth + 1, found);
                }
            } else if name.ends_with(".desktop") {
                found.entry(name).or_insert(path);
            }
        }
    }
    let mut found = HashMap::new();
    for folder in folders {
        walk(&folder.join("applications"), "", 0, &mut found);
    }
    found
}

/// The apps the lists add for a kind of file, take away, and put first.
#[derive(Default)]
struct Choices {
    usual: Vec<String>,
    added: Vec<String>,
    removed: Vec<String>,
}

fn choices(lists: &[String], kind: &str) -> Choices {
    let mut all = Choices::default();
    for text in lists {
        for (section, into) in
            [("Default Applications", &mut all.usual), ("Added Associations", &mut all.added), ("Removed Associations", &mut all.removed)]
        {
            let found = group(text, section).filter(|(key, _)| *key == kind).flat_map(|(_, v)| v.split(';'));
            into.extend(found.filter(|v| !v.is_empty()).map(String::from));
        }
    }
    all
}

/// The `mimeapps.list` files, the ones that count most first.
fn lists() -> Vec<String> {
    let system = std::env::var_os("XDG_CONFIG_DIRS").filter(|d| !d.is_empty()).unwrap_or_else(|| "/etc/xdg".into());
    let desktops = std::env::var("XDG_CURRENT_DESKTOP").unwrap_or_default().to_lowercase();
    let folders = std::iter::once(xdg("XDG_CONFIG_HOME", ".config")).chain(std::env::split_paths(&system))
        .chain(data_folders().into_iter().map(|f| f.join("applications")));
    folders.flat_map(|folder| {
        let own = desktops.split(':').filter(|d| !d.is_empty()).map(|d| format!("{d}-mimeapps.list"));
        own.chain(["mimeapps.list".to_owned()]).filter_map(move |name| std::fs::read_to_string(folder.join(name)).ok()).collect::<Vec<_>>()
    }).collect()
}

fn openers_in(folders: &[PathBuf], lists: &[String], kind: &str, language: &str) -> Vec<Opener> {
    let Choices { usual, added, removed } = choices(lists, kind);
    let mut all: Vec<(Opener, String)> = desktop_files(folders).into_iter().filter_map(|(id, path)| {
        let app = entry(&std::fs::read_to_string(&path).ok()?, language)?;
        let wanted = usual.contains(&id) || added.contains(&id) || (app.types.iter().any(|t| t == kind) && !removed.contains(&id));
        // It's no help offering to open a book in the program that's asking.
        (wanted && id != format!("{APP_ID}.desktop")).then(|| (Opener { name: app.name, usual: false, id: path.to_string_lossy().into_owned() }, id))
    }).collect();
    let first = usual.iter().find(|id| all.iter().any(|(_, known)| known == *id));
    for (opener, id) in &mut all {
        opener.usual = Some(&*id) == first;
    }
    all.sort_by(|a, b| (!a.0.usual, &a.1).cmp(&(!b.0.usual, &b.1)));
    all.into_iter().map(|(opener, _)| opener).collect()
}

/// The apps that open this file, the usual one first.
pub fn openers(file: &Path) -> Vec<Opener> {
    if !file.extension().is_some_and(|e| e.eq_ignore_ascii_case("epub")) {
        return Vec::new();
    }
    openers_in(&data_folders(), &lists(), "application/epub+zip", &language())
}

/// Starts it and forgets it, but takes its exit, so it doesn't linger as a dead process.
fn launch(command: &mut Command) {
    if let Ok(mut child) = command.stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null()).spawn() {
        std::thread::spawn(move || child.wait());
    }
}

pub fn open_with(file: &Path, opener: &Opener) {
    let Ok(text) = std::fs::read_to_string(&opener.id) else { return };
    let Some(app) = entry(&text, &language()) else { return };
    let words = command_line(&app.exec, file, &app.name, Path::new(&opener.id));
    if let Some((program, arguments)) = words.split_first() {
        launch(Command::new(program).args(arguments));
    }
}

/// As the Swift app's Linux version says it.
pub const REVEAL: &str = "Show in Files";

pub fn reveal(file: &Path) {
    let file = file.to_path_buf();
    std::thread::spawn(move || {
        let picked = session().is_some_and(|bus| {
            Proxy::new(&bus, "org.freedesktop.FileManager1", "/org/freedesktop/FileManager1", "org.freedesktop.FileManager1")
                .is_ok_and(|files| files.call::<_, _, ()>("ShowItems", &(vec![uri(&file)], "")).is_ok())
        });
        if !picked {
            // No file manager that can pick a file: the folder it's in, at least.
            let folder: &OsStr = if file.is_dir() { file.as_os_str() } else { file.parent().unwrap_or(&file).as_os_str() };
            launch(Command::new("xdg-open").arg(folder));
        }
    });
}

type Done = Box<dyn FnOnce(Vec<PathBuf>)>;

thread_local! {
    /// What to do with each chooser's answer, kept on the main thread, which is the only one that may run it.
    static WAITING: RefCell<HashMap<u64, Done>> = RefCell::default();
}

/// The desktop's own file window, through the portal. `done` gets what was picked, or nothing.
pub fn choose(window: &Window, what: Choose, done: impl FnOnce(Vec<PathBuf>) + 'static) {
    static NEXT: AtomicU64 = AtomicU64::new(0);
    let number = NEXT.fetch_add(1, Ordering::Relaxed);
    // The portal can tie its window to an X11 one. Wayland needs a handle winit doesn't offer, so there it floats free.
    let parent = match window.window_handle().map(|h| h.as_raw()) {
        Ok(RawWindowHandle::Xlib(x)) => format!("x11:{:x}", x.window),
        Ok(RawWindowHandle::Xcb(x)) => format!("x11:{:x}", x.window.get()),
        _ => String::new(),
    };
    WAITING.with_borrow_mut(|waiting| waiting.insert(number, Box::new(done)));
    std::thread::spawn(move || {
        let picked = ask_portal(&parent, what, number).unwrap_or_default();
        let _ = slint::invoke_from_event_loop(move || {
            let done = WAITING.with_borrow_mut(|waiting| waiting.remove(&number));
            if let Some(done) = done {
                done(picked);
            }
        });
    });
}

fn ask_portal(parent: &str, what: Choose, number: u64) -> Option<Vec<PathBuf>> {
    // No time limit: a person may take as long as they like over choosing.
    let bus = Connection::session().ok()?;
    let token = format!("asteria{}_{number}", std::process::id());
    let sender = bus.unique_name()?.trim_start_matches(':').replace('.', "_");
    let request = ObjectPath::try_from(format!("/org/freedesktop/portal/desktop/request/{sender}/{token}")).ok()?;
    let answers = |path: ObjectPath<'static>| {
        Proxy::new(&bus, "org.freedesktop.portal.Desktop", path, "org.freedesktop.portal.Request").ok()?.receive_signal("Response").ok()
    };
    // Listening before asking, so a quick answer isn't missed.
    let mut heard = answers(request.to_owned())?;
    let books = what == Choose::Books;
    let mut options: HashMap<&str, Value> = HashMap::from([
        ("handle_token", Value::from(token.as_str())),
        ("accept_label", Value::from(what.button())),
        ("modal", Value::from(true)),
        ("multiple", Value::from(books)),
        ("directory", Value::from(!books)),
    ]);
    if books {
        let epubs = ("EPUB books", vec![(0u32, "*.epub"), (0, "*.EPUB"), (1, "application/epub+zip")]);
        options.insert("filters", Value::from(vec![epubs]));
    }
    let chooser = portal(&bus, "org.freedesktop.portal.FileChooser")?;
    let handle: OwnedObjectPath = chooser.call("OpenFile", &(parent, what.message(), options)).ok()?;
    // Very old portals name the request their own way.
    if handle.as_str() != request.as_str() {
        heard = answers(ObjectPath::from(handle))?;
    }
    let (code, mut results): (u32, HashMap<String, OwnedValue>) = heard.next()?.body().deserialize().ok()?;
    if code != 0 {
        return None;
    }
    let uris: Vec<String> = results.remove("uris")?.try_into().ok()?;
    Some(uris.iter().filter_map(|u| from_uri(u)).collect())
}

/// Brings the copy that's already running to the front. X11 only: Wayland lets no program raise another's window.
pub fn show_other() {
    let _ = raise_other();
}

fn raise_other() -> Option<()> {
    use x11rb::properties::WmClass;
    let (x, screen) = x11rb::connect(None).ok()?;
    let root = x.setup().roots.get(screen)?.root;
    let atom = |name: &str| Some(x.intern_atom(false, name.as_bytes()).ok()?.reply().ok()?.atom);
    let listed = x.get_property(false, root, atom("_NET_CLIENT_LIST")?, xproto::AtomEnum::WINDOW, 0, 4096).ok()?.reply().ok()?;
    let mut windows: Vec<u32> = listed.value32().into_iter().flatten().collect();
    if windows.is_empty() {
        windows = x.query_tree(root).ok()?.reply().ok()?.children;
    }
    let other = windows.into_iter().find(|&w| {
        let class = WmClass::get(&x, w).ok().and_then(|c| c.reply_unchecked().ok().flatten());
        class.is_some_and(|c| c.class() == APP_ID.as_bytes() || c.instance() == APP_ID.as_bytes())
    })?;
    // 2 says it's asked for by the person, not by a program on its own account.
    let ask = xproto::ClientMessageEvent::new(32, other, atom("_NET_ACTIVE_WINDOW")?, [2u32, 0, 0, 0, 0]);
    let to = xproto::EventMask::SUBSTRUCTURE_NOTIFY | xproto::EventMask::SUBSTRUCTURE_REDIRECT;
    x.send_event(false, root, to, ask).ok()?;
    x.map_window(other).ok()?;
    x.flush().ok()
}

/// `asteria --cover IN OUT LONGEST SMALLEST MOST_PIXELS`, for the importer, which has no decoder of its own on Linux: a
/// picture made into a small JPEG. It's a process of its own, so a picture made to break a decoder takes nothing with it.
/// Returns what to exit with.
pub fn shrink_cover(arguments: &[OsString]) -> u8 {
    let [from, to, longest, smallest, most] = arguments else { return 2 };
    let number = |n: &OsString| n.to_str().and_then(|n| n.parse::<u64>().ok());
    let (Some(longest), Some(smallest), Some(most)) = (number(longest), number(smallest), number(most)) else { return 2 };
    // Nothing here should need long: whatever does is stopped.
    let cpu = libc::rlimit { rlim_cur: 20, rlim_max: 20 };
    // SAFETY: it only reads the limit it's given.
    unsafe { libc::setrlimit(libc::RLIMIT_CPU, &cpu) };
    match shrunk(Path::new(from), Path::new(to), longest as u32, smallest, most) {
        Some(()) => 0,
        None => 1,
    }
}

fn shrunk(from: &Path, to: &Path, longest: u32, smallest: u64, most: u64) -> Option<()> {
    use image::{DynamicImage, ImageDecoder, ImageReader, Rgb, RgbImage, codecs::jpeg::JpegEncoder, imageops::FilterType};
    // The kind is told by the first bytes, not by the name.
    let decoder = ImageReader::open(from).ok()?.with_guessed_format().ok()?.into_decoder();
    let mut decoder = decoder.ok()?;
    // Before any of it is unpacked.
    let (w, h) = decoder.dimensions();
    if w == 0 || h == 0 || u64::from(w) * u64::from(h) > most || u64::from(w.min(h)) < smallest {
        return None;
    }
    // Turned the way its camera held it.
    let turn = decoder.orientation().ok();
    let mut picture = DynamicImage::from_decoder(decoder).ok()?;
    if let Some(turn) = turn {
        picture.apply_orientation(turn);
    }
    if picture.width().max(picture.height()) > longest {
        picture = picture.resize(longest, longest, FilterType::Triangle);
    }
    // A JPEG has no see-through parts: white shows there, as on paper.
    let see_through = picture.to_rgba8();
    let flat = RgbImage::from_fn(see_through.width(), see_through.height(), |x, y| {
        let [r, g, b, a] = see_through.get_pixel(x, y).0;
        Rgb([r, g, b].map(|c| ((u32::from(c) * u32::from(a) + 255 * u32::from(255 - a)) / 255) as u8))
    });
    let mut file = std::io::BufWriter::new(std::fs::File::create(to).ok()?);
    flat.write_with_encoder(JpegEncoder::new_with_quality(&mut file, 80)).ok()?;
    file.flush().ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A folder of its own, gone when the test is.
    struct Dir(PathBuf);

    impl Dir {
        fn new(name: &str) -> Dir {
            let dir = std::env::temp_dir().join(format!("asteria-linux-{name}-{}", std::process::id()));
            let _ = std::fs::remove_dir_all(&dir);
            std::fs::create_dir_all(&dir).unwrap();
            Dir(dir.canonicalize().unwrap())
        }
    }

    impl Drop for Dir {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    #[test]
    fn the_clock_only_goes_forward_on_a_grid() {
        let (a, b) = (now(), now());
        assert!(b >= a);
        let length = 1.0 / 60.0;
        let next = after(100.0, length);
        assert!(next > 100.0 && next - 100.0 <= length + 1e-9);
        assert!((after(next + 1e-6, length) - next - length).abs() < 1e-9);
        sleep_until(a + 0.02);
        assert!(now() >= a + 0.02);
    }

    #[test]
    fn trashed_things_keep_a_note_of_where_they_were() {
        let dir = Dir::new("trash");
        let bin = dir.0.join("Trash");
        for n in 0..2 {
            let book = dir.0.join("a book, é");
            std::fs::create_dir(&book).unwrap();
            std::fs::write(book.join("pack"), "x").unwrap();
            let landed = trash_into(&bin, &book).unwrap();
            assert!(!book.exists() && landed.join("pack").exists());
            let name = if n == 0 { "a book, é" } else { "a book, é.2" };
            assert_eq!(landed, bin.join("files").join(name));
            let note = std::fs::read_to_string(bin.join("info").join(format!("{name}.trashinfo"))).unwrap();
            assert!(note.starts_with("[Trash Info]\nPath=/"), "{note}");
            assert!(note.contains("/a%20book%2C%20%C3%A9\nDeletionDate=2"), "{note}");
        }
    }

    #[test]
    fn a_link_goes_and_what_it_points_to_stays() {
        let dir = Dir::new("link");
        let (real, link) = (dir.0.join("real"), dir.0.join("link"));
        std::fs::write(&real, "x").unwrap();
        std::os::unix::fs::symlink(&real, &link).unwrap();
        trash_into(&dir.0.join("Trash"), &link).unwrap();
        assert!(real.exists() && link.symlink_metadata().is_err());
    }

    #[test]
    fn trashing_nothing_is_an_error_and_leaves_no_note() {
        let dir = Dir::new("none");
        assert!(trash_into(&dir.0.join("Trash"), &dir.0.join("nothing")).is_err());
        assert!(std::fs::read_dir(dir.0.join("Trash/info")).map_or(true, |mut notes| notes.next().is_none()));
    }

    #[test]
    fn uris_and_back() {
        let path = Path::new("/tmp/a b/#1 é.epub");
        assert_eq!(uri(path), "file:///tmp/a%20b/%231%20%C3%A9.epub");
        assert_eq!(from_uri(&uri(path)).as_deref(), Some(path));
        assert_eq!(from_uri("file://localhost/x").as_deref(), Some(Path::new("/x")));
        assert_eq!(from_uri("https://example.com/x"), None);
    }

    #[test]
    fn exec_lines_are_taken_apart_as_the_standard_says() {
        let (file, at) = (Path::new("/b/a book.epub"), Path::new("/usr/share/applications/x.desktop"));
        let words = |exec: &str| command_line(exec, file, "X", at).into_iter().map(|w| w.into_string().unwrap()).collect::<Vec<_>>();
        assert_eq!(words("reader %f"), ["reader", "/b/a book.epub"]);
        assert_eq!(words(r#""/opt/My Reader/run" --title=50%% %i %U"#), ["/opt/My Reader/run", "--title=50%", "/b/a book.epub"]);
        assert_eq!(words(r#"sh -c "echo \\"hi\\"""#), ["sh", "-c", "echo \"hi\"", "/b/a book.epub"]);
        assert_eq!(words("reader"), ["reader", "/b/a book.epub"]);
    }

    #[test]
    fn openers_are_the_programs_that_say_they_read_epubs() {
        let dir = Dir::new("openers");
        let apps = dir.0.join("applications");
        std::fs::create_dir_all(&apps).unwrap();
        let app = |id: &str, name: &str, more: &str| {
            let text = format!("[Desktop Entry]\nType=Application\nName={name}\nName[de]=Leser\nExec=true %f\n{more}\n");
            std::fs::write(apps.join(format!("{id}.desktop")), text).unwrap();
        };
        app("alpha", "Alpha", "MimeType=application/epub+zip;");
        app("beta", "Beta", "MimeType=text/plain;application/epub+zip;");
        app("gone", "Gone", "MimeType=application/epub+zip;\nTryExec=/no/such/program");
        app("hidden", "Hidden", "MimeType=application/epub+zip;\nNoDisplay=true");
        app("other", "Other", "MimeType=text/plain;");
        app("removed", "Removed", "MimeType=application/epub+zip;");
        app(APP_ID, "Asteria", "MimeType=application/epub+zip;");
        let list = "[Default Applications]\napplication/epub+zip=beta.desktop\n[Removed Associations]\napplication/epub+zip=removed.desktop;\n";
        let found = openers_in(std::slice::from_ref(&dir.0), &[list.into()], "application/epub+zip", "C");
        let seen: Vec<(&str, bool)> = found.iter().map(|o| (o.name.as_str(), o.usual)).collect();
        assert_eq!(seen, [("Beta", true), ("Alpha", false)]);
        let german = openers_in(std::slice::from_ref(&dir.0), &[], "application/epub+zip", "de_DE.UTF-8");
        assert!(german.iter().all(|o| o.name == "Leser"));
    }

    #[test]
    fn a_folder_says_when_it_changes_and_when_it_goes() {
        let dir = Dir::new("watch");
        let folder = dir.0.join("in");
        std::fs::create_dir(&folder).unwrap();
        let (say, hear) = mpsc::channel();
        let events = FolderEvents::new(&folder, move |gone| say.send(gone).unwrap_or_default()).unwrap();
        let next = || hear.recv_timeout(Duration::from_secs(2));
        std::fs::write(folder.join("book.epub"), "x").unwrap();
        assert_eq!(next(), Ok(false));
        while hear.recv_timeout(Duration::from_millis(100)).is_ok() {}
        std::fs::remove_file(folder.join("book.epub")).unwrap();
        assert_eq!(next(), Ok(false));
        std::fs::remove_dir(&folder).unwrap();
        assert_eq!(next(), Ok(true));
        drop(events);
        // The thread lets go of what it was given once it's told to stop.
        while hear.recv_timeout(Duration::from_secs(2)).is_ok() {}
        assert_eq!(next(), Err(mpsc::RecvTimeoutError::Disconnected));
        assert!(FolderEvents::new(&folder, |_| {}).is_none());
    }

    #[test]
    fn dropping_a_watch_ends_its_thread() {
        let dir = Dir::new("drop");
        let (say, hear) = mpsc::channel::<bool>();
        drop(FolderEvents::new(&dir.0, move |gone| say.send(gone).unwrap_or_default()).unwrap());
        assert_eq!(hear.recv_timeout(Duration::from_secs(2)), Err(mpsc::RecvTimeoutError::Disconnected));
    }

    #[test]
    fn keys_the_self_tests_name() {
        assert_eq!(x_key(49, " "), Some(65));
        assert_eq!(x_key(123, ""), Some(113));
        assert_eq!(x_key(46, "m"), Some(58));
        assert_eq!(x_key(999, "é"), None);
    }

    #[test]
    fn covers_are_shrunk_flattened_and_refused_past_the_limits() {
        let dir = Dir::new("cover");
        let (from, to) = (dir.0.join("in.img"), dir.0.join("out.jpg"));
        // See-through black, saved as a PNG under a name that doesn't say so.
        image::RgbaImage::from_pixel(1200, 1800, image::Rgba([0, 0, 0, 0])).save_with_format(&from, image::ImageFormat::Png).unwrap();
        let run = |smallest: &str, most: &str| {
            let limits = ["600", smallest, most].map(OsString::from);
            shrink_cover(&[vec![from.clone().into(), to.clone().into()], limits.to_vec()].concat())
        };
        assert_eq!(run("1", "3000000"), 0);
        let out = image::ImageReader::open(&to).unwrap().decode().unwrap().to_rgb8();
        assert_eq!((out.width(), out.height()), (400, 600));
        assert!(out.get_pixel(5, 5).0.iter().all(|&c| c > 250));
        assert_eq!(run("1", "1000000"), 1);
        assert_eq!(run("1300", "3000000"), 1);
        std::fs::write(&from, "not a picture").unwrap();
        assert_eq!(run("1", "3000000"), 1);
    }

    // A stand-in for the desktop, on a session bus of the test's own (`linux/try-rust test` gives it one).
    struct Chooser;

    #[zbus::interface(name = "org.freedesktop.portal.FileChooser")]
    impl Chooser {
        async fn open_file(
            &self, _parent: String, title: String, options: HashMap<String, OwnedValue>,
            #[zbus(header)] header: zbus::message::Header<'_>, #[zbus(connection)] bus: &zbus::Connection,
        ) -> OwnedObjectPath {
            let token: String = options["handle_token"].try_clone().unwrap().try_into().unwrap();
            let sender = header.sender().unwrap().trim_start_matches(':').replace('.', "_");
            let path = OwnedObjectPath::try_from(format!("/org/freedesktop/portal/desktop/request/{sender}/{token}")).unwrap();
            let books: bool = options["multiple"].try_clone().unwrap().try_into().unwrap();
            // The title says which answer to give, so a refusal can be asked for too.
            let code = u32::from(!books && title.contains("watch"));
            let uris = vec!["file:///tmp/a%20book.epub".to_owned()];
            let results = HashMap::from([("uris", Value::from(uris))]);
            bus.emit_signal(None::<&str>, &path, "org.freedesktop.portal.Request", "Response", &(code, results)).await.unwrap();
            path
        }
    }

    struct Settings;

    #[zbus::interface(name = "org.freedesktop.portal.Settings")]
    impl Settings {
        fn read_one(&self, namespace: String, _key: String) -> zbus::fdo::Result<OwnedValue> {
            match namespace.as_str() {
                "org.freedesktop.appearance" => Ok(OwnedValue::from(1u32)),
                _ => Err(zbus::fdo::Error::Failed("not here".into())),
            }
        }
    }

    struct Saver(mpsc::Sender<String>);

    #[zbus::interface(name = "org.freedesktop.ScreenSaver")]
    impl Saver {
        fn inhibit(&self, app: String, _reason: String) -> u32 {
            let _ = self.0.send(format!("held for {app}"));
            7
        }
        fn un_inhibit(&self, cookie: u32) {
            let _ = self.0.send(format!("let go {cookie}"));
        }
    }

    struct Files(mpsc::Sender<String>);

    #[zbus::interface(name = "org.freedesktop.FileManager1")]
    impl Files {
        fn show_items(&self, uris: Vec<String>, _startup: String) {
            let _ = self.0.send(uris.concat());
        }
    }

    #[test]
    fn the_desktop_is_asked_the_way_it_expects() {
        let (say, hear) = mpsc::channel();
        let _desktop = connection::Builder::session().unwrap()
            .serve_at("/org/freedesktop/portal/desktop", Chooser).unwrap()
            .serve_at("/org/freedesktop/portal/desktop", Settings).unwrap()
            .serve_at("/org/freedesktop/ScreenSaver", Saver(say.clone())).unwrap()
            .serve_at("/org/freedesktop/FileManager1", Files(say)).unwrap()
            .name("org.freedesktop.portal.Desktop").unwrap()
            .name("org.freedesktop.ScreenSaver").unwrap()
            .name("org.freedesktop.FileManager1").unwrap()
            .build().expect("a session bus: run under dbus-run-session");
        let next = || hear.recv_timeout(Duration::from_secs(5)).unwrap();

        assert_eq!(ask_portal("", Choose::Books, 1), Some(vec![PathBuf::from("/tmp/a book.epub")]));
        assert_eq!(ask_portal("", Choose::WatchedFolder, 2), None);
        assert_eq!(asks_for_less_motion(), Some(true));
        // No portal inhibitor here, so it's the screen saver that's asked, and told again when the hold is dropped.
        let held = stay_awake().unwrap();
        assert_eq!(next(), "held for Asteria");
        drop(held);
        assert_eq!(next(), "let go 7");
        reveal(Path::new("/tmp/a book.epub"));
        assert_eq!(next(), "file:///tmp/a%20book.epub");
    }

    #[test]
    fn the_time_since_starting_is_short_and_grows() {
        let first = since_start();
        std::thread::sleep(Duration::from_millis(50));
        assert!((0.0..600.0).contains(&first) && since_start() > first, "{first}");
    }

    #[test]
    fn memory_is_read_in_megabytes() {
        assert!((0.1..10_000.0).contains(&footprint()));
    }
}
