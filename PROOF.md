# Proof

Run on 2026-12-16 on kyle-osx (macOS 27.0.1) with `scripts/prove`, which you can run again. Raw output is in `proof/`.

## Compiler

- [x] **All 4 test books import without errors, with times logged.** ORV Main Story was in the folder too, so it's included. [import.txt](proof/import.txt)

  | Book | Time | Chapters | Status windows |
  | --- | --- | --- | --- |
  | Lord of Mysteries | 2.23 s | 1,436 | 0 |
  | Circle of Inevitability | 1.75 s | 1,181 | 0 |
  | I'm an Infinite Regressor | 0.87 s | 487 | 33 |
  | ORV Side Story | 0.88 s | 517 | 318 |
  | ORV Main Story | 0.90 s | 552 | 216 |

- [x] **Unit tests** for the anchor index, timing formula, dash splitting, footnote removal, system messages and cards. 31 Rust and 20 Swift tests pass. [tests.txt](proof/tests.txt)
- [x] **3 cleaned chapters per book saved as text** in `samples/`. Not committed, because it's the books' text.
- [x] **A saved place survives a cleaner change.** 6,785 places saved with the cleaner off all landed in the same paragraph with it on. Another 105 were in text the cleaner removes or rewrites, so there was no same paragraph to find. [reimport.txt](proof/reimport.txt)

## Player

- [x] **Launch to library under 1 second:** 385 ms for a fresh copy, then 263 to 283 ms. The slowest seen all day was 636 ms, right after a build. [launch.txt](proof/launch.txt)
- [x] **Drift under 1% over 2 minutes,** measured in the real window. [timing.txt](proof/timing.txt)

  | Speed | Words | Drift | Furthest any word was from the formula |
  | --- | --- | --- | --- |
  | 300 wpm | 501 | 0.001% | 6.2 ms |
  | 600 wpm | 967 | 0.005% | 6.8 ms |

- [x] **The anchor stays at the same x for 1,000 words in a row:** within 0.02 of a point, measured from the drawn pixels. [anchor.txt](proof/anchor.txt)
- [x] **Every key works, and a card shows and moves on by itself** (3.59 s, formula 3.60 s). [keys.txt](proof/keys.txt)
- [x] **Quitting and reopening resumes at the same word,** even when quitting mid-read. [resume.txt](proof/resume.txt)

## Proof package

- [x] **Recording:** [demo.mp4](proof/demo/demo.mp4), 28 seconds: library, reading, rewinding, pausing with the paragraph, a status card.
- [x] This file.
- [x] How to use it: [README.md](README.md).

## What this doesn't show

- **Launch after a restart wasn't measured.** That needs a reboot. "Fresh copy" is the closest test without one.
- **The recording was made by the app drawing its own window,** not by macOS screen recording, and runs at about 20 frames a second. The app itself is smoother.
- **The key tests send key events through the app's own queue.** Nobody has typed on a real keyboard yet.
- **The spec asks for Literata or Atkinson Hyperlegible.** It uses Apple's New York until you approve the download.
