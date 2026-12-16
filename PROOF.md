# Proof

v1.1, run on 2026-12-16 on kyle-osx (macOS 27.0.1) with `scripts/prove`, which you can run again (about 6 minutes). Raw output is in `proof/`.

## v1.1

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

## v1, run again

- [x] **All 5 books import without errors:** 0.9 to 2.1 s each. [import.txt](proof/import.txt)
- [x] **Unit tests:** 31 Rust and 36 Swift tests pass. [tests.txt](proof/tests.txt)
- [x] **Cleaned chapters saved as text** in `samples/`, 3 per book. Not committed, because it's the books' text.
- [x] **Saved places survive a re-import:** 6,785 in the same paragraph, 0 wrong. Another 105 were in text the cleaner removes or rewrites. [reimport.txt](proof/reimport.txt)
- [x] **Launch to library under 1 second:** 312 ms for a fresh copy, then 208 to 217 ms. [launch.txt](proof/launch.txt)
- [x] **A status window shows as a card and moves on by itself.** [keys.txt](proof/keys.txt)
- [x] **Quitting mid-read and reopening resumes at the same word.** [resume.txt](proof/resume.txt)
- [x] **A v1 progress file keeps its places,** by test and with a copy of Kyle's real one.

## What this doesn't show

- **Clicking and dragging the minimap with a real mouse hasn't been confirmed.** The tests send mouse events through the app's own queue.
- **A few words appear one screen refresh late:** 6 of 482 at 300 wpm and 4 of 962 at 600. It doesn't add up over time. In earlier side-by-side runs it was 4 of 975 words with the minimap and 1 of 950 without, and the minimap added about 0.4 ms of work per word.
- **Launch after a restart wasn't measured.** That needs a reboot.
- **The recording was made by the app drawing its own window,** at about 22 frames a second. The app itself is smoother.
