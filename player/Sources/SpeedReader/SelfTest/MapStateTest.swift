import AppKit
import PlayerCore

extension SelfTest {
    /// `--phase hide` hides the map and quits; `--phase check` finds it hidden, then shows it.
    static func mapstate(_ model: AppModel) async -> Bool {
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            ok = ok && passed
        }
        let hidden = { model.library.loadProgress().minimapHidden }
        if value("--phase") == "hide" {
            let places = model.library.loadProgress().places
            check("it starts visible", model.minimapVisible)
            model.toggleMinimap()
            check("with no book open, toggling saves at once", hidden() == true && model.library.loadProgress().places == places)
            model.toggleMinimap()
            check("and toggling back saves again", hidden() == false)
            guard openBook(model) else { return false }
            press(46, "m")
            check("m hides it", await until(1) { !model.minimapVisible })
            check("and writes that down", await until(1) { hidden() == true })
            check("without touching a reading place", model.library.loadProgress().places == places)
            return ok
        }
        check("it opens hidden", !model.minimapVisible)
        guard openBook(model) else { return false }
        await wait(0.5)
        check("with no strip on screen", model.minimapView.window == nil)
        press(46, "m")
        check("m shows it again", await until(1) { model.minimapVisible })
        check("on screen at 110 wide", await until(1) { model.minimapView.window != nil && model.minimapView.frame.width == 110 })
        check("and writes that down", await until(1) { hidden() == false })
        return ok
    }
}
