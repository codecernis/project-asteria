//! Book compiler: EPUB in, book pack out. The pack format is described in
//! `docs/superpowers/plans/` and read by `player/`.

pub mod clean;
pub mod cover;
mod entities;
pub mod epub;
pub mod html;
pub mod pack;
pub mod token;

/// `what`, and what the system said about it.
pub fn because(what: &str, e: &std::io::Error) -> String {
    let cause = e.to_string();
    format!("{what}: {}.", cause.split(" (os error").next().unwrap_or(&cause))
}
