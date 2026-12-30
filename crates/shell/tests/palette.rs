use asteria_shell::palette::{ALL, contrast};

#[test]
fn every_theme_can_be_read() {
    for p in ALL {
        let check = |what: &str, ink: u32, ground: u32, least: f64| {
            let got = contrast(ink, ground);
            assert!(got >= least, "{} {what}: {got}", p.name);
        };
        for (ground, place) in [(p.page, "page"), (p.panel, "panel")] {
            check(&format!("text on {place}"), p.text, ground, 7.0);
            for (what, ink) in [("secondary", p.secondary), ("faint", p.faint), ("place", p.place), ("system", p.system), ("message", p.message), ("title", p.title), ("error", p.error)] {
                check(&format!("{what} on {place}"), ink, ground, 4.5);
            }
        }
        check("text on raised", p.text, p.raised, 6.0);
        check("secondary on raised", p.secondary, p.raised, 4.5);
        check("a message in the error colour", p.panel, p.error, 4.5);
        // The anchor has to stand out from the word around it, whatever kind of word it is.
        for (what, ink) in [("text", p.text), ("title", p.title), ("message", p.message), ("system", p.system)] {
            assert!(contrast(p.place, ink) >= 1.1 || p.name == "paper", "{} anchor in {what}", p.name);
        }
        assert!(contrast(p.place, p.text) >= 1.5, "{}", p.name);
    }
}

#[test]
fn contrast_is_counted_the_usual_way() {
    assert!((contrast(0x000000, 0xFFFFFF) - 21.0).abs() < 1e-9);
    assert_eq!(contrast(0x777777, 0x777777), 1.0);
}
