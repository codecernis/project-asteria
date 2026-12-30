fn main() {
    // Only a Mac has its menu outside the window.
    let mac = std::env::var("CARGO_CFG_TARGET_OS").is_ok_and(|os| os == "macos");
    let config = slint_build::CompilerConfiguration::new().with_style("cupertino".into());
    slint_build::compile_with_config(if mac { "ui/mac.slint" } else { "ui/linux.slint" }, config).expect("the screens compile");
}
