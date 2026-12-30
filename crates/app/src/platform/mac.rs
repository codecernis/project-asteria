use std::cell::Cell;

use objc2::rc::Retained;
use objc2::runtime::{NSObjectProtocol, ProtocolObject};
use objc2::{DefinedClass, MainThreadMarker, MainThreadOnly, define_class, msg_send, sel};
use objc2_app_kit::{NSApplication, NSCursor, NSEvent, NSEventModifierFlags, NSEventType, NSView, NSWorkspace};
use objc2_foundation::{NSActivityOptions, NSObject, NSPoint, NSProcessInfo, NSRunLoop, NSRunLoopCommonModes, NSString};
use objc2_quartz_core::{CADisplayLink, CAFrameRateRange};
use slint::winit_030::winit::raw_window_handle::{HasWindowHandle, RawWindowHandle};
use slint::winit_030::winit::platform::macos::WindowAttributesExtMacOS;
use slint::winit_030::winit::window::{Window, WindowAttributes};

use super::Frame;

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
pub fn hide_pointer() {
    NSCursor::setHiddenUntilMouseMoves(true);
}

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

/// The page goes right up to the top, with the window's three buttons over it.
pub fn window_attributes(attributes: WindowAttributes) -> WindowAttributes {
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
    let Some(main) = MainThreadMarker::new() else { return };
    let Ok(RawWindowHandle::AppKit(handle)) = window.window_handle().map(|h| h.as_raw()) else { return };
    // SAFETY: winit's handle points at its live NSView, and this is the main thread.
    let view: &NSView = unsafe { handle.ns_view.cast().as_ref() };
    let number = view.window().map_or(0, |w| w.windowNumber());
    let typed = NSString::from_str(typed);
    let event = NSEvent::keyEventWithType_location_modifierFlags_timestamp_windowNumber_context_characters_charactersIgnoringModifiers_isARepeat_keyCode(
        if down { NSEventType::KeyDown } else { NSEventType::KeyUp }, NSPoint::ZERO,
        if command { NSEventModifierFlags::Command } else { NSEventModifierFlags::empty() }, now(), number, None, &typed, &typed, false, code);
    if let Some(event) = event {
        NSApplication::sharedApplication(main).postEvent_atStart(&event, false);
    }
}
