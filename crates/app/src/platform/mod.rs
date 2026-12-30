//! Everything the app asks of the system it runs on. Nothing outside this folder calls macOS or Linux itself.

#[cfg(target_os = "macos")]
mod mac;
#[cfg(target_os = "macos")]
pub use mac::*;

#[cfg(not(target_os = "macos"))]
mod linux;
#[cfg(not(target_os = "macos"))]
pub use linux::*;

/// When a frame will be on screen, on `now`'s clock, and how long until the next.
#[derive(Clone, Copy, Debug)]
pub struct Frame {
    pub shown_at: f64,
    pub length: f64,
}
