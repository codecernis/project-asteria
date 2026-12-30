# The Rust rebuild: progress

The job is in [the handover](superpowers/specs/2026-12-30-rust-handover.md), the way of working in [LOOP.md](../LOOP.md). Trust this file and Git over anyone's memory.

**Kyle's real files at the start,** 2026-12-30 13:52, SHA-1. Check them again at the end:

    5becb6922d31b6f5d19f8f41a91d43a20d2f87f3  progress.json
    7b2d55f776f0732f46d388c10b17806c211b7eb7  settings.json

## Part 1: rules

Plan: port `PlayerCore` to `crates/core` test by test, then print everything both versions make of the five books and compare.

- [x] Every `PlayerCore` test has a Rust twin that passes: `scripts/test-twins`, "all 142 Swift tests have a Rust twin"
- [x] The two agree over the five books: `scripts/compare-rules HOME`, "IDENTICAL: 8321804 words". Every word's time and anchor, blinks, time left, two other pacings, the map, saved places, sentence and chapter jumps, chapter search. A rule changed by 0.001 of a word made it fail
- [x] Read through as a stranger

## Part 2: the reader

Plan: draw the word in `crates/shell`, prove the red letter, then `crates/app`: a model that knows the window's keys and state without Slint (tested without a window), the Slint screen, a frame clock in `platform`, and self-tests run by the app itself.

- [x] The word: shaped by harfrust, outlines by skrifa, drawn by tiny-skia. `cargo test -p asteria-shell --test word`: 1,000 words, five fonts, three sizes, at most 0.073 pt off on ordinary pixels, 0.029 on Retina. A word takes 0.8 ms
- [x] Letters sit where macOS puts them: `scripts/compare-words HOME`, 7,270 real words, three fonts, five sizes
- [x] The reading screen: word, guides, play, hold, speed, jumps, blink, status windows, nod-off, ramp: `scripts/prove-rust keys chapters minimap resume blink cards nodoff chapterend`, all pass with posted key and mouse events. Killed while reading: 1.8, 2.4 and 3.2 s lost. Quit and reopened: the same word
- [x] The red letter on screen, through Slint: `--selftest anchor --words 1000`, three fonts, three sizes, Retina and ordinary pixels (`SLINT_SCALE_FACTOR=1`), 1,000 words each, 553 of them different. At most 0.062 pt off. With the word nudged one pixel it fails. On ordinary pixels the window was 1920 by 1200 points, so its usual size there is only covered by the test of the word above
- [x] The clock: drift and late words beside Swift's. `scripts/compare-timing HOME`, two minutes each, minimap on, one after the other, plugged in, nothing else running, 2026-12-30 17:55. Never more late words than Swift:

  | wpm | Swift drift | Rust drift | Swift late | Rust late | Swift work per word | Rust work per word |
  | --- | --- | --- | --- | --- | --- | --- |
  | 300 | 0.0018% | 0.0011% | 3 | 3 | 3.20 ms | 2.67 ms |
  | 400 | 0.0049% | 0.0036% | 4 | 2 | 3.01 ms | 2.81 ms |
  | 600 | 0.0026% | 0.0020% | 5 | 5 | 3.21 ms | 2.76 ms |

  An earlier run on battery had Rust two behind at 400 (2 against 0) and one ahead at 600, so a difference of one or two is chance. "Late" is when the app finished drawing. Slint then hands the picture over, which was still going when the word was due for 35 to 60 words a run; Swift's test has no such figure to compare
- [x] A 30-minute read at 600 wpm: memory 114.1 MB early, 118.7 MB at the end, drift 0.0001%

## Part 3: the library

Plan: an importer, a folder watcher and a cover store that never wait (threads send, the app polls), tested without a window against the real compiler; a grid that lays out only what's in view; questions drawn in the window; the system's own menus and choosers behind `platform`.

- [x] Imports: queue, progress, ask, replace, cancel, quit, a changed library folder: `cargo test -p asteria-app --test importing`, 9 pass, against the real compiler
- [x] The watched folder: `cargo test -p asteria-app --test watching`, 6 pass, with real files
- [x] Grid, covers, ring, menu, delete, reset: `scripts/prove-rust import delete reset menu watch safety damage`, all pass. Dropping a file from Finder is tried by hand only
- [x] 55 books: first frame 571 ms after the process begins, every cover ready at 792 ms: `scripts/prove-rust launch`
- [x] Scrolling them drops no more frames than Swift. Real wheel events, by turns with Swift's `stressgrid`, three times each on a quiet Mac: Rust 0 of 7,323; Swift 1 of 4,646. `scripts/prove-rust library` once dropped 19 to 26 in a run: it brought the window forward every second, and each time the library reads its folder again. Now it does so once

## Part 4: the rest

Plan: the page view drawn in pieces as they come into view, a chapter list that holds only the rows on screen, Settings in its own window with a real reader for its sample, the opening cover as one overlay that a key ends.

- [x] Page view, chapter list: `scripts/prove-rust chapters minimap keys`
- [x] Settings and themes: `scripts/prove-rust settings`
- [x] The opening and closing cover, Reduce Motion: `scripts/prove-rust motion`

## Part 5: Mac app

- [x] `scripts/build-rust` makes `dist/Asteria Rust.app`, 2.0.0-dev, its own bundle ID and a blue star, signed ad hoc, with every crate's licence inside
- [x] One library, both apps: `scripts/compare-homes`, 49 pass. The same word, settings and order both ways, one app at a time, and a quit from outside saves the place
- [x] Packs: `scripts/compare-packs --hostile`, 55 broken and hostile EPUBs identical to the released importer's, messages, exits and bytes. The five books and 61 made-up ones too, run by a helper
- [x] `scripts/test` passes: Rust, twins and the 181 Swift tests. `scripts/build-app` still builds the Swift app

## Part 6: Linux

Plan: the same app, with `platform/linux.rs` for what only a desktop can do: D-Bus portals, the keep-awake call, X11 and Wayland. Built in Docker against an old glibc, tried on hidden screens. A helper built it; the last fixes were made after merging.

- [x] `linux/build-rust arm64` builds it, and needs glibc 2.35 or newer
- [x] `linux/try-rust arm64 all`: every self-test passes on X11
- [ ] On Wayland all but scrolling pass: see Stuck
- [x] `linux/pack-rust` makes the files for friends, 13 MB, ARM and Intel/AMD. Both install, open and remove cleanly
- [ ] The Intel/AMD one on a real machine: emulated it's too slow for three of the self-tests' time limits
- [x] Found and fixed: Settings had no Ctrl+W, Ctrl+Q or Ctrl+M; its sample could play on after closing; Ctrl and + failed where + needs Shift; the pointer didn't hide on Wayland; Sans wasn't the desktop's own font

## Part 7: compare

Plan: the Swift app's own picture tests (`stills`, `themes`, `readlook`) beside `--selftest look`, then the same words measured in both.

- [x] Library in every state, chapter list, the end, in Mocha and Paper
- [x] Settings, a status window, a system message, the longest word, 640 by 440, beside Swift's: `--selftest look --hard` and Swift's `looks`. Found and fixed: a giant word was cut off, the minimap was left scrolled, theme tiles were blurred, a long folder path lost its end, the end page sat 14 pt low
- [x] Night and Everforest too

Differences left, for Kyle:

- Questions are drawn in the window, with the action above Cancel, not as macOS alerts.
- A greyed menu item says why in its title; Swift has a tooltip.
- The chapter list's scroll bar stays; macOS fades it.
- Small text on dark themes has up to about a tenth less ink. Widths match.
- Settings has Slint's notice, which its licence asks for.

## Stuck

- Scrolling 55 books on Wayland drops one frame of 2,241, 50 ms long, in two runs of three. On X11 it's none in three, and one in an earlier run. It's a virtual machine that draws without a graphics card, so a real screen has to say whether it matters.
