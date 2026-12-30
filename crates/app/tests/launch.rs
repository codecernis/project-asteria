//! Starting the app itself.

use std::process::Command;

/// A build run from where Cargo left it, with no library named, once opened the reader's own.
#[test]
fn a_build_run_by_hand_never_opens_the_real_library() {
    // Should it ever fail, it finds an empty home and not the real one.
    let home = std::env::temp_dir().join(format!("asteria-launch-{}", std::process::id()));
    std::fs::create_dir_all(&home).unwrap();
    let mut app = Command::new(env!("CARGO_BIN_EXE_asteria-app"))
        .arg("--version").env_remove("ASTERIA_HOME").env_remove("XDG_DATA_HOME").env("HOME", &home)
        .spawn().unwrap();
    let mut code = None;
    for _ in 0..100 {
        code = app.try_wait().unwrap();
        if code.is_some() {
            break;
        }
        std::thread::sleep(std::time::Duration::from_millis(100));
    }
    let _ = app.kill();
    let _ = app.wait();
    let left = std::fs::read_dir(&home).unwrap().count();
    std::fs::remove_dir_all(&home).unwrap();
    assert_eq!(code.and_then(|c| c.code()), Some(2), "it refuses");
    assert_eq!(left, 0, "and touches nothing");
}
