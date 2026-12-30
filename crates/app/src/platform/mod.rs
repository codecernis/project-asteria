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

/// A program that opens books, for the Open With menu.
#[derive(Clone, Debug, PartialEq)]
pub struct Opener {
    pub name: String,
    /// The one the system would use.
    pub usual: bool,
    /// How the system knows it.
    pub id: String,
}

/// What a file chooser is for.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Choose {
    Books,
    LibraryFolder,
    WatchedFolder,
}

impl Choose {
    fn message(self) -> &'static str {
        match self {
            Choose::Books => "Choose EPUB files to add to your library.",
            Choose::LibraryFolder => "Choose the folder that holds your books.",
            Choose::WatchedFolder => "Choose the folder to watch for new EPUBs.",
        }
    }
    fn button(self) -> &'static str {
        match self {
            Choose::Books => "Import",
            Choose::LibraryFolder => "Use folder",
            Choose::WatchedFolder => "Watch folder",
        }
    }
}

/// Lets everything else go first: an import must never hold up a word.
pub fn in_background(command: &mut std::process::Command) {
    use std::os::unix::process::CommandExt;
    // SAFETY: between fork and exec, only a call that's allowed there.
    unsafe {
        command.pre_exec(|| {
            libc::setpriority(libc::PRIO_PROCESS, 0, 10);
            Ok(())
        });
    }
}
