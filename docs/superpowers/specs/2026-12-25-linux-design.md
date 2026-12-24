# Asteria for Linux

Kyle has a few friends on Linux who want to use Asteria. He asked for the easiest port that carries over as much as possible, and for a working app, not a test. This is written so a fresh session could build from it alone.

## Goal

A friend downloads one file, unpacks it, drops in an EPUB and reads it to the end over several days, with the words, keys, looks and saved places the Mac has.

**Not building:** a second reading engine, Flathub or any store, automatic updates, syncing between computers, ARM downloads, phones, VoiceOver's Linux counterpart, new features the Mac doesn't have.
**Left out from the Mac:** the cover-opening animation, other panel animations, the demo film and its recorder, moving a library from the app's old name.
**It has failed if** the Mac app behaves differently in any way, a saved place is ever lost, or fixing the cleaner or the reading engine means doing it twice.

## What Kyle decided

- It's for friends who will use it, so the first thing they get is a working reader. It doesn't wait for the smoothness test's results.
- Share as much as possible, by the easiest route.
- Work without touching his screen, mouse or keyboard. Mac checks that open windows wait until he says he's away.

## Approaches

| Way | Trade-off |
| --- | --- |
| **Share the Swift below the screens, rebuild the screens in GTK 4 (picked)** | About two thirds of the app by line count stays one copy. The screens exist twice |
| All in Rust | GTK's Rust libraries are better established, but there would be two reading engines and two sets of app logic to keep in step |
| Run the Mac screens through QuillUI, SwiftCrossUI or SwiftOpenUI | Least new code if it worked. The first two call themselves unfinished, the third is suspended |

## What is already known

From a throwaway test, `spike/linux`, since deleted, in a virtual machine: `PlayerCore` compiles on Linux with two lines changed and passes 142 of its tests; Swift can call GTK 4 directly; the anchor letter holds within 0.05 px; a word draws in under 1 ms; key presses and releases arrive. **Not known:** how it looks on a real screen.

## Structure

One package, one `Asteria` target, split by folder. `Package.swift` leaves out the other system's folder with `#if os(Linux)`.

| Folder in `player/Sources` | Holds | Built on |
| --- | --- | --- |
| `PlayerCore/` | The engine, as now. `Migration.swift` is Mac only | Both |
| `Asteria/` | `AppModel` and its extensions, `Importer`, `Peek`, `Watcher`, `SingleInstance`, `Key` | Both |
| `Asteria/Mac/` | Everything else there today, moved with `git mv`, and the self-tests | Mac |
| `Asteria/Linux/` | The GTK screens and the Linux side of `Desktop` | Linux |
| `CGtk/` | The bridge to GTK, from the test | Linux |

One target, not a new shared one: a separate module would make hundreds of names public and touch every Mac file.

The shared files stop importing AppKit. What they need from the system goes behind names both sides define:

- **`Desktop`:** the clock, pick files or a folder, ask yes or no, move to Trash, keep the screen awake, show a file in its folder, open with another app, hide the pointer.
- **`WordView`, `MinimapView`, `ZoomView`, `Theme`, `CoverStore`:** each side has its own, with the same few properties and calls `AppModel` uses today.

| Mac | Linux |
| --- | --- |
| Display link | GTK frame clock, passing the predicted time on screen |
| Core Text | Pango and Cairo, as in the test |
| `NSOpenPanel`, `NSAlert` | GTK's file and alert dialogs |
| Trash | `g_file_trash` |
| Folder watching | `GFileMonitor`; `WatchState` still decides what's new |
| Keep awake | `gtk_application_inhibit` |
| `~/Library/Application Support/Asteria` | `$XDG_DATA_HOME/asteria`, else `~/.local/share/asteria` |

**Riskiest part, so it's built first:** the shared code uses Swift tasks, timers and the main queue, which GTK's main loop doesn't run by itself. GTK has to be made to run Swift's main queue. A test proves a task, a timer and a finished import all reach the screen while words play. If it can't be done cleanly, those few calls go behind `Desktop` too.

## The importer

Still Rust with no crates, still a separate program run by the app. Changes, all behind `cfg(target_os)` so the Mac's output stays byte for byte the same:

- The default home folder is the Linux one.
- Whether a process is alive is read from `/proc`.
- Covers: Linux has no `sips`, so the importer runs the app's own program with `--cover`, which shrinks one picture with GTK's picture library and exits. A bad picture can then only end that small process. The size limits in `cover.rs` stay. A picture it can't read means no cover, as on the Mac.
- `unzip` comes from the friend's system. If it's missing, the message says to install it.

It's built as a self-contained program, so it doesn't depend on the friend's Linux version.

## What the friend sees

The Mac's layout, wording, colours and four themes, in GTK widgets and drawing: library grid with covers and progress, import by button, Ctrl+O or drop, import rows with Replace and Cancel, reader, status windows, paused text, footer and key hints, minimap, big page view on held `m`, chapter list, book menu, the end page, and Settings in three tabs, watched folder included.

- **Keys** are the Mac's, with Ctrl for ⌘. Delete also deletes a book, besides Ctrl+Backspace.
- **Window:** the desktop's own title bar buttons, on a bar in the theme's colours.
- **Losing focus** pauses and saves, as on the Mac.
- **Typefaces:** Apple's can't be shipped. Serif is Literata, Rounded is Nunito, both under the Open Font Licence and included with their licences. Sans is the system's own.
- **Second launch** brings the open window forward.
- **A library copied from a Mac** works: same files, same places.

## The download

`asteria-linux-x86_64.tar.gz`: the app, the importer, fonts, an icon, `README.txt`, and `install`, which copies everything into `~/.local` and adds Asteria to the app menu. `install --remove` takes it out again and leaves the books. No administrator password, no network.

Needs an Intel or AMD PC with GTK 4.14 and glibc 2.38 or newer: Ubuntu 24.04, Fedora 40, Debian 13, current Arch. This is the kind of file already shown to run. A Flatpak would reach older systems, but asks each friend for a 435 MB runtime and more tools here, so it's only worth it if a friend can't use this.

## Order

Each step ends with its checks passing and a commit.

1. **Split:** move the Mac files, put system calls behind `Desktop`. The Mac app builds and `scripts/test` passes.
2. **Main loop** proven, then the **importer** on Linux with its own tests.
3. **First readable version:** import, library, reader, status windows, all reading keys, saved places. Packed and handed to Kyle for his friends while the rest goes on.
4. **The rest:** minimap, big page view, chapter list, book menu, settings and themes, watched folder.
5. **Proof,** docs, and removing `spike/linux`.

## Done means

Evidence goes in `PROOF.md`; screenshots are looked at, not just taken.

- [ ] `scripts/test` passes on the Mac, and Kyle's five books import byte for byte as on `main`
- [ ] `scripts/prove` passes on the Mac, run when Kyle says he's away
- [x] The engine's tests and the importer's tests pass on Linux
- [x] On pretend Wayland and X11 screens, a script imports a book, reads, quits, reopens at the same word, and uses every key in the README's tables
- [x] The anchor letter stays within 0.1 px over 1,000 words
- [x] At 400 wpm for five minutes, lateness doesn't build up: the last minute's words are no later than the first minute's, within one frame
- [x] Broken, huge and hostile EPUBs from `scripts/make-books` and the tests are refused as on the Mac
- [x] Killing the app or the importer at any moment loses no book and no more than 5 seconds of reading place
- [x] A library made on the Mac opens at the same word
- [x] Every screen is checked by eye in all four themes, at normal and double scale
- [ ] The packed file installs, runs and removes itself as an ordinary user on a clean Ubuntu 24.04
- [ ] A friend reads a chapter on a real screen and says it's smooth. Only Kyle's friends can tick this

## Downloads

| What | From | Size |
| --- | --- | --- |
| Rust's standard library for Linux, Intel/AMD and ARM | static.rust-lang.org, through `rustup target add` | 41 MB + 31 MB |
| Literata, upright | github.com/google/fonts, `ofl/literata` | 1 MB |
| Nunito, upright | github.com/google/fonts, `ofl/nunito` | 0.3 MB |
| `zip`, `unzip` for the test machine | Ubuntu's packages | Under 1 MB (estimate) |

Swift and GTK are already there from the test.

## Left to the builder

File names inside `Linux/`, how each screen divides between widgets and drawing, how the pretend-screen tests are written, and anything that doesn't change what a friend sees. Calls go in `DECISIONS.md`.

Nothing is pushed, released or merged without Kyle's word.
