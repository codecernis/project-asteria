# Proof

v1.2, run on 2026-12-17 on kyle-osx (macOS 27.0.1). `scripts/prove` (about 12 minutes) and `scripts/stress` (about 45) run it all again. Raw output is in `proof/` and `proof/stress/`.

**Not finished.** These logs are from commit `3098d76`. After them, only the library grid changed (how covers are drawn, so scrolling stays smooth). Then the Mac locked itself, and nothing on screen can be checked behind the lock screen. Left to do, about 20 minutes with the Mac unlocked and plugged in:

- [ ] Scrolling 55 covers, measured again
- [ ] `scripts/prove` once more on the new grid, and a look at the new stills
- [ ] Install v1.2 in `~/Applications` (v1.1 is still the one there)

## v1.2

- [x] **All v1 and v1.1 checks still pass,** with the new ones: 23 of 23 rows in `scripts/prove`. 50 Rust and 95 Swift tests. [tests.txt](proof/tests.txt)
- [x] **The anchor is fixed at every text size:** within 0.02 pt over 1,000 words at the smallest, default and largest, with and without the minimap. [anchor.txt](proof/anchor.txt)
- [x] **Drift under 1%:** [timing.txt](proof/timing.txt), [timing-hold.txt](proof/timing-hold.txt)

  | Speed | Words | Drift | Furthest any word was from the formula |
  | --- | --- | --- | --- |
  | 300 wpm | 481 | 0.003% | 4.8 ms |
  | 600 wpm | 962 | 0.004% | 8.2 ms |
  | 400 wpm with Space held (200) | 160 | 0.007% | 5.5 ms |

- [x] **Settings** are saved and used, and survive a restart. [settings.txt](proof/settings.txt)
- [x] **Import** by button, ⌘O and drag; Replace keeps your place, also while the book is open and playing. [import-ui.txt](proof/import-ui.txt)
- [x] **Delete** goes to the Trash and leaves the EPUB byte for byte as it was. [delete.txt](proof/delete.txt)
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
- [ ] **Used for a week without issues.**

### Stress tests

| Test | Result |
| --- | --- |
| 55 books in the library | Opens in 0.7 s the first time, then 0.24 to 0.30 s. **Scrolling dropped 2 or 3 frames in 3 of 4 trips: failed.** Changed since, see above. [library.txt](proof/stress/library.txt) |
| 30 minutes at 600 wpm | 14,463 words, 0.0003% drift, memory flat at 87 to 88 MB. [soak.txt](proof/stress/soak.txt) |
| Reading while 5 books import | 0.03% drift, 55 words shown during the imports. [importing.txt](proof/stress/importing.txt) |
| Five kinds of broken file | A plain message each, nothing left behind. [badfiles.txt](proof/stress/badfiles.txt) |
| 10,000 random keys, three times | 0 problems in 303 checks, every key delivered. [spam.txt](proof/stress/spam.txt) |
| Deleting the open book, or one being imported | Pass. [deletes.txt](proof/stress/deletes.txt) |
| Library folder missing, renamed or read-only | Pass in all 9 combinations. [folder.txt](proof/stress/folder.txt) |
| A 50,000-word chapter | Opens in 85 ms at worst (limit 100). [huge.txt](proof/stress/huge.txt) |

### What this doesn't show

- **A real mouse, trackpad and keyboard.** The tests send events through the app's own queue. The drag in the film is a stand-in for the Finder's.
- **A few words appear one screen refresh late:** 69 of 14,463 in the 30-minute read. It doesn't add up.
- **The focus tests had help:** the script asks macOS to bring its own window forward, because an app started from a script may not.
- **Launch after a restart.** That needs a reboot.

# Earlier versions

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
- [x] **Launch to library under 1 second:** 312 ms for a fresh copy, then 208 to 217 ms. [launch.txt](proof/launch.txt)
- [x] **A status window shows as a card and moves on by itself.** [keys.txt](proof/keys.txt)
- [x] **Quitting mid-read and reopening resumes at the same word.** [resume.txt](proof/resume.txt)
- [x] **A v1 progress file keeps its places,** by test and with a copy of Kyle's real one.


The logs these link to now hold v1.2's numbers; v1.1's own are in git at `b6119dd`.
