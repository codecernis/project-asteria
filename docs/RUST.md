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
- [ ] The reading screen: word, guides, play, hold, speed, jumps, blink, status windows, nod-off, ramp
- [x] The red letter on screen, through Slint: `--selftest anchor --words 1000`, three fonts, three sizes, Retina and ordinary pixels (`SLINT_SCALE_FACTOR=1`), 1,000 words each, 553 of them different. At most 0.062 pt off. With the word nudged one pixel it fails. On ordinary pixels the window was 1920 by 1200 points, so its usual size there is only covered by the test of the word above
- [ ] The clock: drift and late words beside Swift's. `scripts/compare-timing HOME`, two minutes each, minimap on, on battery, 2026-12-30 14:40. Drift passes; 400 wpm needs another go, with the Mac plugged in and quiet:

  | wpm | Swift drift | Rust drift | Swift late | Rust late | Swift work per word | Rust work per word |
  | --- | --- | --- | --- | --- | --- | --- |
  | 300 | 0.0017% | 0.0011% | 2 | 2 | 3.15 ms | 2.52 ms |
  | 400 | 0.0043% | 0.0034% | 0 | 2 | 2.91 ms | 2.50 ms |
  | 600 | 0.0061% | 0.0050% | 5 | 4 | 3.01 ms | 2.65 ms |

## Part 3: the library

Plan: an importer, a folder watcher and a cover store that never wait (threads send, the app polls), tested without a window against the real compiler; a grid that lays out only what's in view; questions drawn in the window; the system's own menus and choosers behind `platform`.

- [x] Imports: queue, progress, ask, replace, cancel, quit, a changed library folder: `cargo test -p asteria-app --test importing`, 9 pass, against the real compiler
- [x] The watched folder: `cargo test -p asteria-app --test watching`, 6 pass, with real files
- [ ] Grid, covers, ring, menu, delete, reset, drop
- [ ] Self-tests with real keys and clicks, 55 books, launch time

## Part 4: the rest

Plan: the page view drawn in pieces as they come into view, a chapter list that holds only the rows on screen, Settings in its own window with a real reader for its sample, the opening cover as one overlay that a key ends.

- [ ] Page view, chapter list
- [ ] Settings and themes
- [ ] The opening and closing cover, Reduce Motion

## Part 5: Mac app

## Part 6: Linux

## Part 7: compare

Plan: the Swift app's own picture tests (`stills`, `themes`, `readlook`) beside `--selftest look`, then the same words measured in both.

- [x] Library in every state, chapter list, the end, in Mocha and Paper
- [ ] Settings, the page view, a status window, a system message, the longest word, 640 by 440, beside Swift's

Differences left, for Kyle:

- Questions are drawn in the window, with the action above Cancel, not as macOS alerts.
- A greyed menu item says why in its title; Swift has a tooltip.
- The chapter list's scroll bar stays; macOS fades it.
- Small text on dark themes has up to about a tenth less ink. Widths match.
- Settings has Slint's notice, which its licence asks for.

## Stuck

Nothing.
