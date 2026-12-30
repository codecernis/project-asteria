use std::path::PathBuf;
use std::process::ExitCode;

use asteria_app::app::App;
use asteria_app::model::Model;
use asteria_app::{platform, selftest, single};
use asteria_core::Library;
use asteria_shell::folders;
use slint::ComponentHandle;

fn main() -> ExitCode {
    // The importer runs this program to shrink a cover (`asteria --cover`): no window, no library, and it's done.
    #[cfg(target_os = "linux")]
    {
        let arguments: Vec<_> = std::env::args_os().skip(1).collect();
        if arguments.first().is_some_and(|a| a == "--cover") {
            return ExitCode::from(platform::shrink_cover(&arguments[1..]));
        }
    }
    // A launch that is only a test must never open the real library, and nor must a build that isn't finished.
    let own_home = std::env::var_os("ASTERIA_HOME").filter(|home| !home.is_empty()).map(PathBuf::from);
    if own_home.is_none() && (selftest::requested() || cfg!(debug_assertions) || straight_from_cargo()) {
        eprintln!("This launch needs ASTERIA_HOME set to a folder of its own.");
        return ExitCode::from(2);
    }
    let root = own_home.unwrap_or_else(|| folders::data("Asteria"));
    let Some(_claim) = single::claim(&root) else {
        println!("Asteria is already open on this library.");
        platform::show_other();
        return ExitCode::SUCCESS;
    };
    match run(Library::new(&root)) {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("Asteria couldn't open its window: {error}");
            ExitCode::FAILURE
        }
    }
}

/// Still in Cargo's own folder, so run by someone building it rather than reading with it.
fn straight_from_cargo() -> bool {
    std::env::current_exe().is_ok_and(|exe| exe.parent().is_some_and(|folder| folder.with_file_name("CACHEDIR.TAG").exists()))
}

fn run(library: Library) -> Result<(), slint::PlatformError> {
    platform::start(&std::env::var("ASTERIA_RENDERER").unwrap_or("femtovg".into()))?;
    let app = App::new(Model::new(library))?;
    app.ui.show()?;
    app.hear_the_system();
    app.start_library();
    selftest::run(&app);
    slint::run_event_loop()?;
    app.finish();
    Ok(())
}
