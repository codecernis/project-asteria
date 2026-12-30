# Asteria in Rust: handover

2026-12-30. Kyle asked for Asteria to be rebuilt first on the new stack, ahead of Hestia and Argus. Kyle is away and wants it done without check-ins. This doc is enough to build from. The prompt that drives the work is [LOOP.md](../../../LOOP.md).

## Goal

The same Asteria, written once in Rust with [Slint](https://slint.dev) screens, for Mac and Linux. It replaces the Swift Mac app and the Swift and GTK Linux app. A reader shouldn't lose a word, a place, a setting or a key.

**It has failed if** it reads less smoothly than today's app, or loses Kyle's place in a book.

## Don't build

- New features. Ideas go in `IDEAS.md`
- Anything for Windows or a phone. Just don't block them: no Mac or Linux calls outside `platform`
- A second importer, or a new book format
- A shared repo for other apps. Kyle hasn't agreed to one

## Settled

| Decision | Why |
| --- | --- |
| Slint `=1.19.1`, default features off, FemtoVG drawing, no Skia | Tested on this Mac. Skia may fetch ready-made binaries |
| **Draw the word ourselves,** with `skrifa` and `tiny-skia`, as a picture of the word's strip only | Slint's text was up to 1.10 points off and its shapes 1.26. Ours was within 0.052 over 929 words. A whole-window picture made frames late |
| Rules never import Slint | They're tested without a window, and screens can be replaced |
| Parts other apps will want go in one crate, `crates/shell`: colours, word drawing, folders | So it can be lifted out later |
| Same library, `progress.json`, `settings.json`, pack format and `.lock` file | Going back means opening the old app |
| Swift stays in the repo, untouched, until Kyle says otherwise | It's the reference to test against |

**Timing, measured 2026-12-30,** on this Mac at 120 Hz, Low Power Mode off, 25 seconds each:

| | 400 wpm | 600 wpm |
| --- | --- | --- |
| Swift 1.1.0, words late for their frame | 0 of 135 | 2 of 204 |
| Slint test, words that missed their frame | 0 of 162 | 1 of 245 |

The two count slightly differently, and the Slint test had no minimap or library behind it. The throwaway code is in `~/developer/project/hestia`, branch `spike/look-test`, `spike/look/src/main.rs`: read `put`, `Pen` and `Face`. Don't copy it whole. It ignores kerning.

## Where things are

| What | Where |
| --- | --- |
| Importer, already Rust, 2,458 lines | `src/`, tests in `tests/import.rs` |
| Reading rules, 1,951 lines of Swift | `player/Sources/PlayerCore/`, tests in `player/Tests/` |
| App logic both versions share, 1,380 lines | `player/Sources/Asteria/*.swift` |
| Screens: Mac and Linux | `player/Sources/Asteria/Mac/`, `.../Linux/` |
| Word geometry | `Mac/WordView.swift`; its Linux twin explains the letter's true middle |
| Every key | The two tables in `README.md` |
| What must keep working, and the faults that must not come back | `PROOF.md`, `CHECKS.md` |
| Designs | `docs/superpowers/specs/`, above all `2026-12-23-premium-design.md` and `2026-12-25-linux-design.md` |
| Colours | `player/Sources/PlayerCore/Palette.swift`, four themes |
| Fonts, with their licences | `linux/fonts/` |

## Suggested shape

    Cargo.toml          workspace
    src/                the importer, as it is
    crates/core/        reading rules, ported from PlayerCore
    crates/shell/       colours, word drawing, folders
    crates/app/         Slint screens, app logic, platform.rs

The builder may change this, and logs why.

## Parts, in order

1. **Rules.** Port `PlayerCore` to `crates/core`, tests first, each Swift test by name. Leave out `Migration.swift`: the move from the old app's name is done. Then compare the two: a small Swift program and a Rust one each print every word's time and anchor, chapter and sentence jumps, and saved places, for all five of Kyle's books. The output must be identical.
2. **The reader.** Word, guides, play, pause, hold for half speed, speed, jumps, blink, status windows, nod-off, ramp. Real shaping, so letters sit as they do now. Slint doesn't say when a frame will show, so find the best clock there is and prove the drift.
3. **The library.** Covers, import by file window and by drop, search, delete to the Trash, the watched folder, damaged files.
4. **The rest.** Minimap, page view, chapter list, settings, four themes, key hints, the opening and closing cover, Reduce Motion.
5. **Mac app.** `scripts/build-rust` makes `dist/Asteria Rust.app`, version `2.0.0-dev`, with its own bundle ID and icon.
6. **Linux.** Build and test in the Docker setup in `linux/`, on hidden screens, then a file for friends.
7. **Compare.** Every screen beside the Swift one, in all four themes, at 960×600 and 640×440.

## Limits

- **Never open, change or test against the real library,** `~/Library/Application Support/Asteria`. Set `ASTERIA_HOME` to a throwaway folder and import copies of the books in `~/Documents/Books`. Record the SHA-1 of the real `progress.json` and `settings.json` at the start and check them at the end.
- **Never replace `~/Applications/Asteria.app`.** Kyle uses it.
- **No push, merge, tag, release or pull request.** Commit on this branch.
- **This repo is public.** No AI credit line on commits, no book text, no private notes, no full home paths. Run `scripts/scan` before calling anything done.
- **Downloads:** Kyle said yes on 2026-12-30 to anything the job needs. Keep to packages from crates.io, and what the Linux build's Docker image needs. Pin exact versions, check each licence fits MIT, and log name, size and reason in `DECISIONS.md`. Read a small crate's code before using it. No new apps or tools on the Mac.
- No Rust tests that leave windows open. Timing tests need the screen awake, unlocked, and Low Power Mode off: run them one at a time with nothing else running, and write down if a run wasn't.
- Slint's free licence asks for an "About Slint" notice in the app: put it in Settings. Record it beside the fonts' credits.

## Left to the builder

Crate layout, the clock, how to draw the minimap (a picture is likely fastest), file window and Trash crates, and test tooling. Log each in `DECISIONS.md`, newest section at the top, titled "Rust".

## Done means

Evidence for each goes in `PROOF.md` under "Rust, not merged".

- [x] Every `PlayerCore` test has a Rust twin that passes, apart from Migration, and the list of names is checked by a script
- [x] The comparison over the five books is identical
- [x] The red letter stays within 0.1 points over 1,000 words, in every font, at the smallest, normal and largest text, at Retina and ordinary pixels
- [x] At 300, 400 and 600 wpm for two minutes each, with the minimap showing: drift under 0.01%, and no more late words than the Swift app timed the same day, the same way
- [x] A 30-minute read: memory flat within 10 MB
- [x] Every key in the README does what it says, with real key presses
- [x] Killed while reading: under 5 seconds lost, three times. Quit and reopened: the same word
- [x] A library written by the Swift app opens at the right word, and the other way round
- [x] Both apps can't have one library open at once
- [x] Import gives byte-identical packs to today's importer. The hostile and broken EPUBs give the same messages
- [x] Opens in under a second, with 55 books. Scrolling them drops no more frames than Swift
- [x] Every fault in `CHECKS.md` that isn't about Swift, GTK or migration has a check here
- [ ] The Linux build passes the same checks on hidden screens (all on X11; on Wayland all but scrolling, see `docs/RUST.md`)
- [x] `scripts/test` and `scripts/scan` pass, and the Swift app still builds
- [x] Every screen looked at beside the Swift one, and each difference listed for Kyle

**Only Kyle can tick:** it feels as good to read in. A real Linux screen. VoiceOver.
