//! What the Settings window works out for itself.

use asteria_app::settings::shorten;

#[test]
fn a_long_path_loses_its_middle() {
    let wide = |text: &str| text.chars().count() as f32;
    let path = "/Volumes/An External Drive/Reading Material/Books für mich/Asteria Library";
    assert_eq!(shorten(path, 200.0, &wide), path);
    let short = shorten(path, 40.0, &wide);
    assert_eq!(short.chars().count(), 40);
    assert!(short.starts_with("/Volumes/") && short.contains('…') && short.ends_with("/Asteria Library"), "{short}");
    assert_eq!(shorten(path, 0.5, &wide), "…");
    assert_eq!(shorten("", 0.0, &wide), "");
}
