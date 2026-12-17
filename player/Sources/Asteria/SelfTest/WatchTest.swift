import AppKit
import PlayerCore

extension SelfTest {
    /// The watched folder, end to end, with real files and the real importer. `--phase arm` then `--phase pick`
    /// are the app closed in between: a file put in the folder while it's closed is picked up at the next launch.
    static func watch(_ app: AppDelegate) async -> Bool {
        let model = app.model
        let importer = model.importer
        let fm = FileManager.default
        var ok = true
        func check(_ what: String, _ passed: Bool) {
            print("  \(passed ? "ok  " : "FAIL") \(what)")
            fflush(stdout)
            ok = ok && passed
        }
        importer.doneSeconds = 0.5
        var finished: [String] = []
        let real = importer.onDone
        importer.onDone = { id in
            finished.append(id)
            real?(id)
        }
        func ids() -> Set<String> { Set(model.library.books().map(\.id)) }
        func rows(_ matching: (Importer.Job) -> Bool) -> Bool { importer.jobs.contains(where: matching) }
        func activate() { app.applicationDidBecomeActive(Notification(name: NSApplication.didBecomeActiveNotification)) }

        // The app closed in between.
        if let phase = value("--phase") {
            let base = (value("--scratch").map { URL(filePath: $0) } ?? fm.temporaryDirectory).appending(path: "watch-closed")
            let folder = base.appending(path: "Drop Here")
            if phase == "arm" {
                try? fm.removeItem(at: base)
                try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
                _ = tinyEpub(title: "Watch Before", in: folder)
                _ = tinyEpub(title: "Watch Closed", in: base)
                model.useWatchedFolder(folder, enabling: true)
                await wait(1.5)
                check("armed on the folder", model.settings.watching && model.watcher != nil)
                check("what was there is seen, not imported", model.settings.seen.count == 1 && model.books.isEmpty)
                // Quit with imports still to do: they aren't lost, the next launch does them.
                for i in 1...5 { _ = tinyEpub(title: "Watch Quit \(i)", in: base) }
                for i in 1...5 { try? fm.copyItem(at: base.appending(path: "Watch Quit \(i).epub"), to: folder.appending(path: "Watch Quit \(i).epub")) }
                check("five files are handed over", await until(10) { importer.jobs.count == 5 })
                let open = importer.jobs.filter(\.unfinished).map(\.file.lastPathComponent)
                check("quitting with \(open.count) unfinished", open.count >= 3)
                check("which aren't saved as seen", open.allSatisfy { model.library.settings().seen[$0] == nil })
                return ok
            }
            // pick: the shell has copied Watch Closed.epub into the folder meanwhile.
            check("the launch scan picks up the file added while closed", await until(30) { model.books.contains { $0.title == "Watch Closed" } && importer.jobs.allSatisfy { !$0.unfinished } })
            await wait(2.5)
            check("and the five that a quit cut short", (1...5).allSatisfy { i in model.books.contains { $0.title == "Watch Quit \(i)" } })
            check("and not the one that was there before", model.books.count == 6)
            check("each once", Set(finished).count == finished.count && !rows { $0.needsYou })
            check("now they are all seen", model.library.settings().seen.count == 7)
            return ok
        }

        let work = scratch("watch")
        let watched = work.appending(path: "Drop Here")
        try? fm.createDirectory(at: watched, withIntermediateDirectories: true)
        func put(_ source: URL, as name: String) { try? fm.copyItem(at: source, to: watched.appending(path: name)) }
        let existing = tinyEpub(title: "Watch Existing", in: work)
        let fresh = tinyEpub(title: "Watch Fresh", in: work)
        put(existing, as: "existing.epub")

        // Switching on adopts what's there.
        model.useWatchedFolder(watched, enabling: true)
        check("it is on", model.settings.watching && model.watcher != nil)
        await wait(3)
        check("a file that was already there is ignored", model.books.isEmpty && importer.jobs.isEmpty)
        check("and counted as seen, with size and time", model.settings.seen["existing.epub"]?.contains("-") == true)

        // A new file comes in, once.
        put(fresh, as: "fresh.epub")
        check("a new file is imported", await until(30) { model.books.contains { $0.title == "Watch Fresh" } })
        _ = await importerSettles(importer)
        await wait(3)
        check("once", finished.count == 1 && model.books.count == 1)
        check("and no row is left asking or failed", !rows { $0.needsYou })

        // A slow copy: five parts over three seconds, imported once, whole.
        let slow = tinyEpub(title: "Watch Slow", in: work)
        let bytes = (try? Data(contentsOf: slow)) ?? Data()
        let target = watched.appending(path: "slow.epub")
        fm.createFile(atPath: target.path, contents: nil)
        let out = try? FileHandle(forWritingTo: target)
        let part = (bytes.count + 4) / 5
        var early = false
        for i in 0..<5 {
            try? out?.write(contentsOf: bytes[min(i * part, bytes.count)..<min((i + 1) * part, bytes.count)])
            await wait(0.6)
            if i < 4, rows({ _ in true }) || model.books.count > 1 { early = true }
        }
        try? out?.close()
        check("nothing was taken while it was still growing", !early)
        check("it is imported once it stops", await until(30) { model.books.contains { $0.title == "Watch Slow" } })
        _ = await importerSettles(importer)
        check("whole: both chapters, no failed row", model.books.first { $0.title == "Watch Slow" }?.chapters.count == 2 && !rows { $0.needsYou })
        await wait(2.5)
        check("and only once", finished.count == 2)

        // A duplicate asks, as a row; no pop-up.
        put(fresh, as: "fresh again.epub")
        check("a duplicate asks in a row", await until(30) { rows { $0.state == .asking } })
        check("with no sheet or panel", model.mainWindow?.attachedSheet == nil && model.sheet == nil && model.chooser == nil)
        if let job = importer.jobs.first(where: { $0.state == .asking }) { importer.cancel(job.id) }
        await wait(2.5)
        check("Cancel ends it, and it isn't asked again", importer.jobs.isEmpty && finished.count == 2)

        // A bad file fails once and isn't tried again.
        try? Data("this is not an epub".utf8).write(to: watched.appending(path: "bad.epub"))
        check("a bad file gets a failed row", await until(30) { rows { if case .failed = $0.state { true } else { false } } })
        // A row can't be dismissed while its process is still ending.
        _ = await until(5) { importer.runningProcessID == nil }
        for job in importer.jobs { importer.dismiss(job.id) }
        await wait(3.5)
        check("and is not retried \(importer.jobs.map { "\($0.file.lastPathComponent) \($0.state)" })", importer.jobs.isEmpty)

        // Reading carries on when a file arrives, and when a duplicate does.
        guard let book = model.books.first(where: { $0.title == "Watch Fresh" }) else { return false }
        model.open(book)
        guard let reader = model.reader else { return false }
        reader.rampEnabled = false
        reader.play(CACurrentMediaTime())
        model.refresh()
        let third = tinyEpub(title: "Watch Third", in: work)
        put(third, as: "third.epub")
        check("a file arriving while reading is imported", await until(30) { model.library.books().contains { $0.title == "Watch Third" } })
        _ = await importerSettles(importer)
        check("reading was not disturbed", model.reader === reader && reader.playing && model.screen == .reader)
        put(fresh, as: "fresh once more.epub")
        check("a duplicate while reading still only makes a row", await until(30) { rows { $0.state == .asking } })
        let at = reader.index
        await wait(1.5)
        check("with reading still moving", model.reader === reader && reader.playing && reader.index > at && model.mainWindow?.attachedSheet == nil)
        model.close()
        for job in importer.jobs { importer.cancel(job.id) }

        // Off means off; switching on again adopts, so the file put there meanwhile stays out.
        model.setWatching(false)
        check("off: no watcher", model.watcher == nil && !model.settings.watching)
        let counted = finished.count
        put(tinyEpub(title: "Watch Off", in: work), as: "off.epub")
        await wait(3.5)
        check("a file added while off is not imported", finished.count == counted && importer.jobs.isEmpty)
        model.setWatching(true)
        await wait(3.5)
        check("switched on again, it counts as already there", finished.count == counted && importer.jobs.isEmpty)

        // The folder deleted and made again.
        try? fm.removeItem(at: watched)
        check("a deleted folder is reported", await until(5) { model.watchMissing })
        try? fm.createDirectory(at: watched, withIntermediateDirectories: true)
        activate()
        check("on activation the new folder is found", await until(5) { !model.watchMissing })
        put(tinyEpub(title: "Watch Reborn", in: work), as: "reborn.epub")
        check("and it works again", await until(30) { model.books.contains { $0.title == "Watch Reborn" } })
        _ = await importerSettles(importer)
        check("the old names were dropped from seen", !model.settings.seen.keys.contains("existing.epub"))

        // A library folder that can't take files: nothing is handed over or marked seen, until it can.
        let counted2 = finished.count
        let missing = work.appending(path: "Gone Library")
        model.useLibraryFolder(missing)
        check("the library folder is missing", model.library.access == .missing)
        put(tinyEpub(title: "Watch Later", in: work), as: "later.epub")
        await wait(3.5)
        check("a missing library gets nothing", finished.count == counted2 && importer.jobs.isEmpty)
        check("and the file isn't marked seen", model.settings.seen["later.epub"] == nil)
        model.useLibraryFolder(nil)
        let books = model.library.booksFolder
        try? fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: books.path)
        check("a read-only library is not ready", model.library.access == .readOnly)
        activate()
        await wait(3.5)
        check("a read-only library gets nothing either", finished.count == counted2 && importer.jobs.isEmpty && model.settings.seen["later.epub"] == nil)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: books.path)
        activate()
        check("when it can take files, the file is picked up", await until(30) { model.books.contains { $0.title == "Watch Later" } })
        _ = await importerSettles(importer)

        // Files that are gone leave `seen`.
        try? fm.removeItem(at: watched.appending(path: "later.epub"))
        activate()
        check("a file taken away leaves seen", await until(5) { model.settings.seen["later.epub"] == nil })
        check("seen is on disk", model.library.settings().seen == model.settings.seen)
        return ok
    }
}
