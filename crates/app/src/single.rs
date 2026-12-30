//! Two copies on one library would overwrite each other's places: each keeps them in memory and saves the whole file.

use std::fs::{File, OpenOptions, TryLockError};
use std::path::Path;

/// Held for as long as the app runs; the system lets go of it however the app ends.
pub struct Claim(#[expect(dead_code)] Option<File>);

/// Takes the library for this process, with the same lock the Swift app takes. `None` if another copy has it.
/// Child processes don't inherit it, or an importer that outlives the app would keep it.
pub fn claim(home: &Path) -> Option<Claim> {
    let _ = std::fs::create_dir_all(home);
    // Can't tell; a home that can't be written to can't be overwritten either.
    let Ok(file) = OpenOptions::new().create(true).truncate(false).read(true).write(true).open(home.join(".lock")) else {
        return Some(Claim(None));
    };
    match file.try_lock() {
        Ok(()) => Some(Claim(Some(file))),
        Err(TryLockError::WouldBlock) => None,
        Err(TryLockError::Error(_)) => Some(Claim(None)),
    }
}
