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
- [ ] The red letter on screen, through Slint
- [ ] The clock: drift and late words beside Swift's

## Part 3: the library

## Part 4: the rest

## Part 5: Mac app

## Part 6: Linux

## Part 7: compare

## Stuck

Nothing.
