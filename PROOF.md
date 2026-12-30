# Proof

`proof/` and `proof/stress/` are from 1.1.0, run on 2026-12-23 at commit `c454667` on `feat/premium`, apart from the 30-minute read, which is from `aa50d60`. All on kyle-osx (macOS 27.3). `scripts/prove` (about 14 minutes) and `scripts/stress` (about 45) run it all again. Raw output is in `proof/` and `proof/stress/`.

## Rust, 2026-12-30 (on `claude/rust-rebuild-a95e93`, not merged)

The whole app written again in Rust with Slint. Raw output is in `proof/rust/`; the job is in [the handover](docs/superpowers/specs/2026-12-30-rust-handover.md). To run it again: `scripts/test`, `scripts/build-rust`, `scripts/prove-rust`, `scripts/compare-homes`, `scripts/compare-timing HOME`, and for Linux `linux/build-rust`, then `linux/try-rust arm64 all`. All on kyle-osx, macOS 27.3, on copies of Kyle's five books or made-up ones.

- [x] **Every reading rule's test has a Rust twin,** 142 of 142, checked by `scripts/test-twins`. Moving a pre-Asteria library is left out, as the handover says.
- [x] **The reading rules agree with Swift over the five books,** 8,321,804 words: every time, red letter, blink, pause, map and saved place. A rule changed by a thousandth of a word made the comparison fail.
- [x] **The red letter stays within 0.062 pt** over 1,000 words (553 different), in three fonts at three sizes, on Retina and on ordinary pixels: 18 runs, limit 0.1. That's the middle of the letter's solid pixels. A second, rougher reading that counts the blurred edges too gives up to 0.19 on Retina and 0.31 on ordinary pixels. [anchor.txt](proof/rust/anchor.txt)
- [x] **300, 400 and 600 wpm, two minutes each, minimap showing:** drift at most 0.0036%. Late words 3, 2 and 5; Swift, by turns with it, 3, 4 and 5. An earlier run on battery had Rust 2 and Swift 0 at 400, so a difference this size is chance. [timing.txt](proof/rust/timing.txt)
- [x] **A 30-minute read at 600 wpm:** memory 114.1 MB early and 118.7 MB at the end, drift 0.0001%, 16 of 14,447 words late. Other work was running. [long-read.txt](proof/rust/long-read.txt)
- [x] **Every key in the README,** as key events sent to the window: [keys.txt](proof/rust/selftests/keys.txt), [chapters.txt](proof/rust/selftests/chapters.txt), [minimap.txt](proof/rust/selftests/minimap.txt)
- [x] **Killed while reading: 1.8, 2.4 and 3.2 s lost.** Quit and opened again: the same word. [resume.txt](proof/rust/selftests/resume.txt)
- [x] **One library, both apps.** Each opens the other's at the same word, with the same settings and order, and neither opens a library the other has open: 49 checks. [homes.txt](proof/rust/homes.txt)
- [x] **Imports are byte for byte the released importer's:** the five books, 61 made-up ones and 55 broken or hostile EPUBs, with the same messages. [packs-hostile.txt](proof/rust/packs-hostile.txt)
- [x] **55 books: the first frame 571 ms after launch,** every cover at 792 ms. Scrolling dropped 0 of 7,323 frames in three runs; Swift, by turns with it, 1 of 4,646. Coming back to the front while scrolling costs a frame or two, as the library reads its folder again. [launch.txt](proof/rust/selftests/launch.txt), [scrolling.txt](proof/rust/scrolling.txt)
- [x] **`scripts/test` passes:** 284 Rust and 181 Swift tests. `scripts/scan` is clean, and the Swift app still builds. [test.txt](proof/rust/test.txt)
- [x] **Kyle's own library is as it was:** `progress.json` and `settings.json` had the same SHA-1 at 13:52 and at the end.
- [x] **Every fault in `CHECKS.md`** that isn't about Swift, GTK or the old library has a check: [rust-checks.md](docs/rust-checks.md).
- [x] **Every screen looked at beside Swift's,** in all four themes. What differs is listed in [RUST.md](docs/RUST.md).
- [ ] **Linux, on hidden screens in a virtual machine, ARM.** On X11 every self-test passes. On Wayland all but one do: scrolling 55 books drops one frame of 2,241 in two runs of three, with no graphics card to draw it. The red letter there is checked at one size. [linux/](proof/rust/linux/)
- [x] **The files for friends install, open and remove themselves** as an ordinary user, ARM and Intel/AMD, on Ubuntu 22.04. The library stays. On ARM the crates' tests pass there: 298.
- [ ] **The Intel/AMD file on a real machine.** Here it only runs emulated, about 25 times slower than ARM (first frame 6.3 s against 0.24). `resume` and `settings` pass; `import` and `launch` run out of time, and `keys` passes two times of three with the first key lost. That fits slowness, but nothing here can prove it. [keys](proof/rust/linux/x86_64-keys.txt), [import and launch](proof/rust/linux/x86_64-import-launch.txt)
- [ ] **Kyle:** whether it feels as good to read in. A real Linux screen. VoiceOver.

Not shown: a book dragged in from Finder, a real hand on the keyboard, wheel or trackpad, the right-click menu as macOS draws it, a Russian or Greek keyboard, logging out, and the screen going to sleep. On Linux: a real desktop, its file window and dragging, the pointer hiding, and any graphics card. "Late" is when the app has finished drawing; for 35 to 60 words a run Slint was still handing the picture over when the word was due, and Swift's test has no such figure.

**A mistake to know about:** at 16:59 an unfinished Rust build was started by hand without a test folder and had Kyle's real library open for about two minutes. Nothing changed: same checksums, no newer file. A build in Cargo's folder now refuses to start that way.

## Linux, 2026-12-25 (on `feat/linux`, not merged)

All of it ran on hidden screens in a virtual machine, on Ubuntu 24.04. Raw output is in `proof/linux/`. To run it again: `linux/build`, then `linux/try NAME`, with `ASTERIA_SCREEN=wayland` for Wayland.

- [x] **Every key in the README's tables,** with real key presses: 48 checks on X11 and the same 48 on Wayland. [keys.txt](proof/linux/keys.txt), [keys-wayland.txt](proof/linux/keys-wayland.txt)
- [x] **Mouse, minimap, page view and the cover's menu** on both, 20 checks; **every setting** by its own control and the watched folder, 21. [mouse.txt](proof/linux/mouse.txt), [settings.txt](proof/linux/settings.txt)
- [x] **The file window, the delete question and a file dragged in,** for real, on X11. [dialogs.txt](proof/linux/dialogs.txt)
- [x] **The red letter stays within 0.1 px** over 1,000 different words, in each of the three typefaces. [hold.txt](proof/linux/hold.txt)
- [x] **Five minutes at 400 wpm:** the last fifth is as late as the first, within 0.1 ms, on X11 and Wayland. 99.9% of words come within a frame of their moment on X11 and 96.5% on Wayland. [steady-x11.txt](proof/linux/steady-x11.txt), [steady-wayland.txt](proof/linux/steady-wayland.txt)
- [x] **Quit and opened again: the same word. Killed while reading: under 5 seconds lost,** three times. The importer killed five times over a book already there: nothing changed. [safety.txt](proof/linux/safety.txt)
- [x] **Broken, odd and huge EPUBs:** 20 files, the same messages and the same 1,262 files as the Mac's importer. [hostile.txt](proof/linux/hostile.txt)
- [x] **A library from the Mac's importer opens at the right word.** The place in it was written by hand in the Mac's format, not by the Mac app.
- [x] **The engine's tests on Linux:** 142. The other 39 are about moving an old Mac library, which Linux leaves out. **The importer's:** 58 + 32.
- [x] **Every screen looked at** in all four themes at normal size; and again at double size.
- [x] **The packed file installs, runs and removes itself** as an ordinary user, on ARM and on Intel/AMD (emulated), both on Ubuntu 24.04. [pack-x86_64.txt](proof/linux/pack-x86_64.txt) Books and places stay, someone else's `asteria` is left alone.
- [x] **The Mac app is unharmed:** it builds, and the Rust tests pass, 58 + 32. After the last changes Kyle's five books import exactly as before the split.
- [x] **A fresh review** found 12 faults and no crash or lost place. All 12 fixed.
- [x] **The Mac's tests after the last changes:** 58 + 32 Rust, 181 Swift, all pass.
- [x] **`scripts/scan` is clean** on every branch and tag. The Linux tests' made-up users, `reader` and `friend`, are let through by their whole name, as Kyle agreed; `scripts/test-scan` checks that a longer name, or a real one beside them, is still caught.
- [x] **The install command in the README and release notes** works as printed on the packed Intel/AMD file, as an ordinary user, and so does `--remove`. `linux/test-pack x86_64` passes again. 2026-12-26, Ubuntu 24.04, emulated.
- [ ] **`scripts/prove` on the Mac.** It opens windows, so it waits until Kyle is away.
- [ ] **A friend reads a chapter on a real screen and says it's smooth.** Only they can tick this.

**Speed, 2026-12-26.** The ARM build in a virtual machine on the M1 Pro, 4 cores, with nothing drawn by a graphics card. Kyle's five books. To run it again: `linux/bench FOLDER`. [speed.txt](proof/linux/speed.txt)

| What | Measured |
| --- | --- |
| Importing a book | 1.0 to 2.2 s. The Mac's own importer took 1.1 to 2.6 s on the same five |
| Memory while importing | 124 to 295 MB at most |
| From launch to a window | 122 ms, middle of seven |
| From launch to a book open at its place | 107 ms, middle of seven |
| Reading for 20 s | 7.9% of one core; 133 MB, the same at the end |

These aren't a friend's numbers: the Intel/AMD build only runs emulated here, so timing it would say nothing. Launches after the first find the files already in memory. Timing on screen was measured at 400 wpm only.

Not shown: any real Linux screen or graphics card. Fedora, Debian and Arch, which should have what it needs but weren't tried. Fractional scaling, touchscreens, a screen reader. Dialogs and dragging on Wayland. Chinese, Japanese and Korean letters, as the test system has no font for them.

## v1.1.0, 2026-12-23 (merged into `main` and installed, not released)

- [x] **`scripts/prove` passes in full,** 35 of 35. Drift is at most 0.004%, and the red letter stays within 0.03 pt over 1,000 words at every size.
- [x] **`scripts/stress`, seven rows of eight:** 55-book library, reading while importing, broken files, 30,000 random keys, deleting, missing folders, a huge book.
- [ ] **The eighth, the 30-minute read, wasn't finished.** The first run stopped at 22 minutes because of the new nod-off setting, which the test now turns off. The second read for about 24 minutes with memory steady at 91 to 96 MB, then Kyle closed the Mac. He accepted that as enough to merge. The drift over a long read wasn't measured on 1.1; over two minutes it's 0.004%. [soak.txt](proof/stress/soak.txt)
- [x] **Scrolling 55 books drops no frame** at 120 Hz, with the new ring, lifted cover and spacing.
- [x] **Every choice in Settings is clicked, saved and reaches the reader.** Keys pressed in the middle of the animations work at once, and nothing covers the word. [premium.txt](proof/premium.txt)
- [x] **Every screen looked at** in all four themes at 960×600, and in Mocha at 640×440. The opening and closing cover looked at frame by frame in the film, where two faults showed; both fixed and filmed again.
- [x] **Tests:** 58 + 32 Rust, 181 Swift. Each new behaviour's test failed first.
- [x] **Pacing fits the books:** of 8.3 million words in Kyle's five, 5 don't follow the importer's rule, all glitch text.
- [x] **Kyle's five books import with the same text,** and lone marks go from 4,052 to 138.
- [x] **The installed copy matches the build,** version 1.1.0, signature valid. It opened a clone of Kyle's library in 0.65 s, and his `progress.json` and `settings.json` had the same SHA-1 before and after.
- [ ] **Kyle:** whether it feels premium, which no test can say. Whether 20 minutes is right for nodding off.

Not shown: Reduce Motion wasn't switched on and looked at. Closing the lid in the middle of the long read did stop the words, but it wasn't a planned test. The trackpad tap can't be tested. VoiceOver wasn't tried. The other three themes weren't looked at in the smallest window.

## Reading feel, 2026-12-23 (merged and installed)

- [x] **`scripts/prove` passes in full** at commit `018e4d6`: 34 of 34, with the v1.0.2 cleaner in it. This is what `proof/` now holds. Drift 0.0029% at 300 wpm and 0.0002% at 600.
- [x] **The blink is on screen:** six of the same word gave five blinks of 49 to 59 ms, with no red letter during each and one after. [blink.txt](proof/blink.txt)
- [x] **A 6 s break starts the sentence again, a 1 s one doesn't.** Same file.
- [x] **Tests:** 56 + 32 Rust, 159 Swift. The new ones failed first.
- [ ] **Kyle:** whether the blink feels right.

Not shown: `scripts/stress` on this version.

## v1.0.2, 2026-12-23 (merged into `main` and installed, not released)

- [x] **Tests pass:** 56 + 32 Rust and 151 Swift, plus the rebrand and scan scripts' own tests. Clippy has no warnings.
- [x] **Each fix's test failed first.** The slow case ran for over five minutes before the fix and is under two seconds now.
- [x] **Kyle's five books lose no words** against the 1.0.1 importer. Four are identical; in Lord of the Mysteries one chapter changed, where two price lists are now cards.
- [x] **Random markup:** 10,387 chapters from two made-up books, none the player would refuse. An earlier build of the fix did 20,605.
- [x] **The new cards looked at in the installed app:** a table card, its zoom and minimap, and full 20-line cards at 960×600 and 640×440. Nothing cut off.
- [x] **The installed copy matches the build,** version 1.0.2, signature valid. `progress.json` had the same SHA-1 before and after.
- [ ] **Kyle:** a real webnovel with its stats in tables, looked at on screen.

Not shown: `scripts/prove` and `scripts/stress` haven't been run on this version. A 20-line card whose lines also wrap wasn't looked at. No real book with table or `<pre>` status windows was tested, only made-up ones.

## v1.0.1, 2026-12-21 (merged into `main` and released 2026-12-21)

- [x] **Tests pass:** 44 + 32 Rust and 151 Swift, plus the rebrand and scan scripts' own tests. Clippy has no warnings.
- [x] **Each fix's test failed first:** tag text in the paragraph; 1.6 GB written by a lying EPUB; one warning where there should be two.
- [x] **Kyle's five books import the same:** 4,183 files, identical between the installed 1.3.0 importer and this one, apart from the import time. 7.2 s for both.
- [x] **The zip was unpacked and run:** version 1.0.1, signature valid, no home folder in it, and it passes `--selftest damage --phase both`. Its importer turns the README's example into what the README shows.
- [x] **Both warnings looked at in a still:** two lines, nothing cut off.
- [x] **`scripts/prove` passes in full**, on commit `c74b865` and Kyle's five books: 33 of 33 rows, none failed. Drift was 0.0006% at 300 wpm and 0.0037% at 600; the cold launch took 399 ms. The zip holds exactly the app it tested. [tests.txt](proof/tests.txt)
- [x] **Six of the film's stills looked at:** library, settings, a word, the zoom, the chapter list and a status window all draw properly.
- [x] **The published zip is the tested one:** downloaded from the release page without a login, same SHA-256 (`4fa4f4b2…`), signature valid.
- [ ] **Kyle:** the Open Anyway steps, on a copy downloaded with a browser.

Not shown: `scripts/stress` (not run again), any other Mac, or any macOS older than 27.

## The v1.0 release, 2026-12-18 (on `release/v1.0`, not merged)

The code is `main` with the audit and attack-audit fixes, plus the version set to 1.0.0. Run by Claude while Kyle was out, on his five books in `~/Documents/Books`.

- [x] **`scripts/test` passes:** 43 + 31 Rust tests and 151 Swift tests. `cargo clippy --all-targets` has no warnings. `scripts/scan` gives CLEAN.
- [x] **`scripts/prove` passes in full:** 33 of 33 rows, 470 checks, none failed. [tests.txt](proof/tests.txt)
- [x] **`scripts/stress` passes in full:** all 8 rows. 30 minutes at 600 wpm drifted 0.0002% (14,464 words, worst single word 14.3 ms off), memory flat at 85–88 MB. Two runs of about 10,000 random keys, every one reaching the window. No dropped frames that were the app's while scrolling the library. [soak.txt](proof/stress/soak.txt) · [spam.txt](proof/stress/spam.txt) · [library.txt](proof/stress/library.txt)
- [x] **The film's stills looked at on screen:** the library with covers, a word with its red letter, a status window and the zoom all draw properly. [demo/](proof/demo/)
- [ ] **Kyle:** a look at the release notes ([docs/release-notes-v1.0.md](docs/release-notes-v1.0.md)) before the tag is pushed.

Not shown: any Mac but this one, or a macOS older than 27. The three small faults from the second audit are still there, listed as known issues in the release notes.

## The attack-audit fixes, 2026-12-18 (merged into `main` and installed 2026-12-18)

Faults from [docs/audit-2026-12-18.md](docs/audit-2026-12-18.md). Reasons are in [DECISIONS.md](DECISIONS.md) and checks in [CHECKS.md](CHECKS.md).

- [x] **`scripts/test` passes:** 43 + 31 Rust tests and 151 Swift tests. `cargo clippy --all-targets` has no warnings.
- [x] **Each fault's test fails without its fix.** Each fix was put back to its old line on its own, in a separate worktree, and its tests run. All 12 failed (faults 1–8, with 2 and 6 covered by more than one test, plus the "Awww." fix the verifier asked for). With the fixes in, all pass.
- [x] **The original attacks now fail safely, re-run on the release build:**
  - The canary EPUB that climbed out with `../` is refused as damaged, and nothing leaked.
  - The 4 GB fake cover imports in 0.11 s with no cover. It took 21 s and 4 GB of temp space before.
  - The 30000×30000 cover imports in 0.04 s with no cover. It took 4.4 s and 3.6 GB before.
- [x] **Still held:**
  - 1,100,000 fuzzed pages, plus 800,000 documents and 400,000 tokenizer calls: no failure, and no fuzz case slower than 200 ms. The separate 0.4–5 MB timing inputs took up to 0.3 s, as before.
  - The `../`, link and zip-bomb tests pass, and so do the damaged-places tests.
  - `scripts/scan` gives CLEAN, and no script changed.
- [x] **Kyle's five books, compiled with the old and new importer from `~/Documents/Books`:** 10 of 4,173 chapters change. Each gains back one or two real story lines that the advert filter had cut, and loses nothing. Seven held "bread at", "spread at", "thread at" or "read at", and three held a drawn-out "Ewwww." or "nowww.". Nothing else changed. The installed library keeps the old copies until a book is imported again; places find their paragraph by its fingerprint, so they survive.
- [x] **An independent Sonnet verifier** checked items 1–9 and the four invariants against the diff: all passed. It found "Awww." cut as an advert (a bare `www.`, already wrong on `main`), now fixed and re-checked: tests, the old-code check, the fuzz run and Kyle's books again. The wiring behind the quit alert has no automated test, only the message text.
- [x] **The quit alert, on screen** (checked by Claude on a `scripts/build-app` copy of this branch, not installed, with a throwaway library):
  - ⌘Q during an import shows "Quit Asteria?" / "A book is still importing. Quit anyway, and it won't be added." with "Keep Importing" and "Quit".
  - "Keep Importing" keeps the app open, and the book finishes.
  - Closing the window during an import shows the same alert.
  - "Quit" closes the app at once, with no second alert and no importer left running.
  - Not looked at on screen: that books from the watched folder don't trigger the alert.
- [x] **`scripts/prove` and `scripts/stress`** ran in full on 2026-12-18, on the v1.0 branch: all pass (above).

## The audit fixes, 2026-12-17 (merged and installed 2026-12-18)

- [x] **Every fix had a test that failed first.** `scripts/test` passes: 66 Rust and 143 Swift tests.
- [x] **Places that can't be read are left alone, and damaged ones are copied,** in the real app, with the message on screen. [damage.txt](proof/damage.txt)
- [x] **Kyle's five books import exactly as before:** 4,173 chapters, byte for byte the same.
- [x] **Every chapter in Kyle's library still opens,** and his three places are there. Opened read-only.
- [x] **No silent loss from damage:** two small EPUBs damaged in 4,851 ways. 15 used to import with a chapter missing; now none do.
- [x] **No crashes:** 1.5 million random pages and as many random books.
- [x] **The 400 MB book is refused at once.** It used to take 37 s and 10 GB. A million `&` takes 0.02 s, was 23 s.
- [x] **Opening a 50,000-word chapter is no slower:** 81 ms at worst (limit 100).
- [x] **The installed app is this build,** and it refuses the oversized book and the book with a link in it, reads the UTF-16 one, and passes `--selftest damage`.
- [x] **In the app:** broken files, safety, delete, the map's state and speed all pass.

Not shown: the whole of `scripts/prove` and `scripts/stress` on this version, and anything older than macOS 27. A book just under the size limit still takes about 5 GB of memory.

## v1.3 — Asteria

- [x] **`scripts/rebrand --dry-run` on a fresh checkout of the old `main` lists every change:** 93 lines in 28 files and 55 renames. The real run printed the same, and a second run changed nothing. [rebrand.txt](proof/rebrand.txt)
- [x] **The old name is gone,** except where it has to be. [old-name.txt](proof/old-name.txt)
- [x] **`scripts/prove` passes in full:** 24 of 24 rows, with 50 Rust and 134 Swift tests (135 now). [tests.txt](proof/tests.txt)
- [x] **The move works on a copy of Kyle's real library:** every book, place, speed and setting is the same, also with per-book speeds and every setting filled in. A second launch moves nothing. A forced failure keeps the old library, shows the message, and imports still land in it. [migration.txt](proof/migration.txt)
- [x] **A custom library folder** is carried over as a setting, and the folder isn't touched. [migration.txt](proof/migration.txt)
- [x] **The real move:** all 4,179 files identical, both places on the same word. [real-move.txt](proof/real-move.txt)
- [x] **`Asteria.app` is in `~/Applications`** and the old app is in the Trash. The library shows in 0.36 s the first time, then about 0.24 s. The one launch that moves the library takes about 1.7 s. [launch.txt](proof/launch.txt)
- [x] **Icon** at [16](proof/icon/16.png), [32](proof/icon/32.png), [128](proof/icon/128.png) and [512](proof/icon/512.png) px, and [all together](proof/icon/sheet.png).
- [x] **Film** with made-up books: [demo.mp4](proof/demo/demo.mp4). Every still was looked at.
- [x] **GitHub:** pushed private first, made public later the same day as `project-asteria`. Checked signed out: a fresh clone matches the local commit, and the scan is clean. [github.txt](proof/github.txt)
- [x] **Whole-branch review:** seven important faults and nine minor ones, all fixed. [CHECKS.md](CHECKS.md)
- [x] **Opened Asteria and my books and places were all there.** (Kyle, 2026-12-18, on the version with the audit fixes: "its there")
- [ ] **Used for a week without issues.** (Kyle)

### Stress tests

| Test | Result |
| --- | --- |
| 55 books in the library | Opens in 0.7 s the first time. No dropped frames. [library.txt](proof/stress/library.txt) |
| 30 minutes at 600 wpm | 14,464 words, 0.0002% drift, memory flat. [soak.txt](proof/stress/soak.txt) |
| Reading while 5 books import | Pass. [importing.txt](proof/stress/importing.txt) |
| Broken files, deletes, missing folders | Pass. [badfiles.txt](proof/stress/badfiles.txt), [deletes.txt](proof/stress/deletes.txt), [folder.txt](proof/stress/folder.txt) |
| A 50,000-word chapter | Opens in 88 ms at worst (limit 100). [huge.txt](proof/stress/huge.txt) |
| 10,000 random keys, three times | The first full run found 1 problem in 303 checks: a test that was too strict, since fixed ([CHECKS.md](CHECKS.md)). The second had 0, but the screen was locked, so its closing timing check couldn't run. The third, with the screen unlocked, passed everything: 0 problems in 303, every key delivered, timing drift 0.04% at worst. [spam.txt](proof/stress/spam.txt) |

### What this doesn't show

- **The "still open" message as a window.** The check behind it is tested, but nobody has seen it on screen.
- **A full disk, or a library on another drive.** Neither was tried.
- **A real mouse, trackpad and keyboard,** as in v1.2.

# Earlier versions

The logs these link to now hold v1.3's results. v1.2's own are in git at `a7367f0`, without the film.

## v1.2

- [x] **All v1 and v1.1 checks still pass,** with the new ones: 23 of 23 rows in `scripts/prove`. 50 Rust and 95 Swift tests. [tests.txt](proof/tests.txt)
- [x] **The anchor is fixed at every text size:** within 0.02 pt over 1,000 words at the smallest, default and largest, with and without the minimap. [anchor.txt](proof/anchor.txt)
- [x] **Drift under 1%:** [timing.txt](proof/timing.txt), [timing-hold.txt](proof/timing-hold.txt)

  | Speed | Words | Drift | Furthest any word was from the formula |
  | --- | --- | --- | --- |
  | 300 wpm | 482 | 0.002% | 5.3 ms |
  | 600 wpm | 965 | 0.001% | 5.2 ms |
  | 400 wpm with Space held (200) | 162 | 0.006% | 15.0 ms |

- [x] **Settings** are saved and used, and survive a restart. [settings.txt](proof/settings.txt)
- [x] **Import** by button, ⌘O and drag; Replace keeps your place, also while the book is open and playing. [import-ui.txt](proof/import-ui.txt)
- [x] **Delete** goes to the Trash and leaves the EPUB untouched. [delete.txt](proof/delete.txt)
- [x] **Right-click menu:** Open With lists the apps, both resets work, and a click opens the book you clicked. [bookmenu.txt](proof/bookmenu.txt)
- [x] **Chapter list** filters and jumps. [chapters.txt](proof/chapters.txt)
- [x] **Switching away pauses and saves,** and doesn't resume by itself. [focus.txt](proof/focus.txt)
- [x] **Each book keeps its own speed; text size is remembered.** [speed.txt](proof/speed.txt)
- [x] **New keys,** with ↑ ↓ and ← no longer doing their v1.1 jobs. [keys.txt](proof/keys.txt)
- [x] **Tap and hold** for Space and `m`. [tap.txt](proof/tap.txt)
- [x] **Watched folder:** new files come in once and whole, also after a quit halfway through. [watch.txt](proof/watch.txt)
- [x] **Covers for all 5 real books,** from the books themselves. Two were WebP. [05-five-books.png](proof/demo/05-five-books.png)
- [x] **The whole-branch review's faults stay fixed.** [safety.txt](proof/safety.txt)
- [x] **Recording:** [demo.mp4](proof/demo/demo.mp4), one minute: import by drag, cover grid, right-click menu, settings, then the reading keys.
- [ ] **Used for a week without issues.** Carried over to v1.3.

### Stress tests

| Test | Result |
| --- | --- |
| 55 books in the library | Opens in 0.7 s the first time, then about 0.36 s. Scrolling drops no frames: three runs, 12 trips from end to end. It failed before the grid was redrawn, with 2 or 3 dropped frames in 3 of 4 trips. [library.txt](proof/stress/library.txt) |
| 30 minutes at 600 wpm | 14,463 words, 0.0003% drift, memory flat at 87 to 88 MB. [soak.txt](proof/stress/soak.txt) |
| Reading while 5 books import | 0.02% drift, 55 words shown during the imports. [importing.txt](proof/stress/importing.txt) |
| Five kinds of broken file | A plain message each, nothing left behind. [badfiles.txt](proof/stress/badfiles.txt) |
| 10,000 random keys, three times | 0 problems in 303 checks, every key delivered. [spam.txt](proof/stress/spam.txt) |
| Deleting the open book, or one being imported | Pass. [deletes.txt](proof/stress/deletes.txt) |
| Library folder missing, renamed or read-only | Pass in all 9 combinations. [folder.txt](proof/stress/folder.txt) |
| A 50,000-word chapter | Opens in 89 ms at worst (limit 100). [huge.txt](proof/stress/huge.txt) |

### What this doesn't show

- **A real mouse, trackpad and keyboard.** The tests send events through the app's own queue. The drag in the film is a stand-in for the Finder's.
- **A few words appear one screen refresh late:** 69 of 14,463 in the 30-minute read. It doesn't add up.
- **The focus tests had help:** the script asks macOS to bring its own window forward, because an app started from a script may not.
- **Launch after a restart.** That needs a reboot.

## v1.1, as run on 2026-12-16

- [x] **All v1 checks still pass.** They're listed below with fresh numbers.
- [x] **Drift under 1% with the minimap visible,** over 2 minutes in the real window. [timing.txt](proof/timing.txt)

  | Speed | Words | Drift | Furthest any word was from the formula |
  | --- | --- | --- | --- |
  | 300 wpm | 482 | 0.001% | 8.0 ms |
  | 600 wpm | 962 | 0.001% | 9.5 ms |

- [x] **The anchor is fixed in each layout:** within 0.02 pt over 1,000 words, at x = 357 with the minimap and x = 403 without. [anchor.txt](proof/anchor.txt)
- [x] **Keys:** `h j k l m`, Shift variants, `j`/`k` pausing playback, `j`/`k` stopping at chapter edges, `[`/`]` doing nothing. [keys.txt](proof/keys.txt)
- [x] **The mark follows the word:** 500 of 500 random `j`/`k` steps. [minimap.txt](proof/minimap.txt)
- [x] **Click to jump:** 20 of 20 clicks and 10 of 10 drag points landed on the word under the pointer. [minimap.txt](proof/minimap.txt)
- [x] **Chapter switch under 100 ms:** 26.5 ms at worst, into Lord of Mysteries' longest chapter (2,999 words) with nothing loaded ahead. [switch.txt](proof/switch.txt)
- [x] **The minimap's on/off state survives a quit.** [mapstate.txt](proof/mapstate.txt)
- [x] **Recording:** [demo.mp4](proof/demo/demo.mp4), 32 seconds: playing with the map dimmed, pausing, `j`/`k`, a click, `l`/`h`, `m`, a status window.
- [x] **README key table updated.**
- [x] **Tested on a real keyboard by Kyle** (2026-12-16: "They work").

## v1

- [x] **All 5 books import without errors:** 0.9 to 2.1 s each. [import.txt](proof/import.txt)
- [x] **Unit tests:** 31 Rust and 36 Swift tests pass. [tests.txt](proof/tests.txt)
- [x] **Cleaned chapters saved as text** in `samples/`, 3 per book. Not committed, because it's the books' text.
- [x] **Saved places survive a re-import:** 6,785 in the same paragraph, 0 wrong. Another 105 were in text the cleaner removes or rewrites. [reimport.txt](proof/reimport.txt)
- [x] **Launch to library under 1 second:** 366 ms for a fresh copy, then 281 to 296 ms. [launch.txt](proof/launch.txt)
- [x] **A status window shows as a card and moves on by itself.** [keys.txt](proof/keys.txt)
- [x] **Quitting mid-read and reopening resumes at the same word.** [resume.txt](proof/resume.txt)
- [x] **A v1 progress file keeps its places,** by test and with a copy of Kyle's real one.


The logs these link to now hold v1.2's numbers; v1.1's own are in git at `eb173f4`.
