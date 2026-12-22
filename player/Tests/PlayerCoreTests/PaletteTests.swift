import Testing

@testable import PlayerCore

@Test(arguments: Settings.ThemeName.allCases)
func everyThemeCanBeRead(name: Settings.ThemeName) {
    let p = Palette.named(name)
    func check(_ what: String, _ ink: Int, on ground: Int, _ least: Double = 4.5) {
        let got = Palette.contrast(ink, ground)
        #expect(got >= least, "\(name) \(what): \(got)")
    }
    for (ground, where_) in [(p.page, "page"), (p.panel, "panel")] {
        check("text on \(where_)", p.text, on: ground, 7)
        for (what, ink) in [("secondary", p.secondary), ("faint", p.faint), ("place", p.place), ("system", p.system), ("message", p.message), ("title", p.title), ("error", p.error)] {
            check("\(what) on \(where_)", ink, on: ground)
        }
    }
    check("text on raised", p.text, on: p.raised, 6)
    check("secondary on raised", p.secondary, on: p.raised)
    check("a message in the error colour", p.panel, on: p.error)
    // The anchor has to stand out from the word around it, whatever kind of word it is.
    for (what, ink) in [("text", p.text), ("title", p.title), ("message", p.message), ("system", p.system)] {
        #expect(Palette.contrast(p.place, ink) >= 1.1 || name == .paper, "\(name) anchor in \(what): \(Palette.contrast(p.place, ink))")
    }
    #expect(Palette.contrast(p.place, p.text) >= 1.5, "\(name)")
}

@Test func contrastIsCountedTheUsualWay() {
    #expect(abs(Palette.contrast(0x000000, 0xFFFFFF) - 21) < 1e-9)
    #expect(Palette.contrast(0x777777, 0x777777) == 1)
}
