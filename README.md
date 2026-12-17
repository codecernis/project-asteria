<img src="docs/icon.png" alt="Asteria's icon: a falling star" width="96">

# Project Asteria

**Asteria** — one word at a time, like falling stars.

An EPUB webnovel reader for Mac. It shows one word at a time, and the red letter holds your eye still. Named after Asteria, the Titaness of falling stars.

## How to use it

1. Add a book: drop an `.epub` on the Asteria window, click **Import**, or press **⌘O**. Several at once is fine. Each shows a bar while it's added, then a cover appears. A book you already have asks **Replace** or **Cancel**, and Replace keeps your place.
2. Click a book, or pick it with the arrow keys and press **Return**. Press **Space** to read. Status windows pause the words and move on by themselves. Tap **Space** to skip one, hold it to keep it open.
3. Tap **Space** to pause. **Hold** it to read at half speed; let go and it's back to full speed.
4. Tap **m** to show or hide the minimap, the strip at the right. **Hold** it for a big view of the page around you. Click a word there to jump to it. Click or drag on the strip to jump too.
5. Press **t** for the chapter list. Type a number or a word to find a chapter, then **Return**.
6. Right-click a book for its menu: Open With, reset progress, Re-import, Delete. **Esc** goes back to the library. Quit whenever you like; it reopens at the same word.

| Key | Does |
| --- | --- |
| **Space**, tap | Play. While playing, pause. On a status window, skip it |
| **Space**, hold | While playing, half speed until you let go. On a status window, keep it open |
| **←** **→** | Speed down or up by 25 wpm |
| **↑** **↓** | Text bigger or smaller |
| **⌘+** **⌘−** | Text bigger or smaller |
| **[** **]** | Back or forward one sentence |
| **h** / **l** | Previous or next chapter |
| **j** / **k** | Back or forward one word |
| **t** | Chapter list |
| **m**, tap | Show or hide the minimap |
| **m**, hold | Big view of the page; click a word to jump. Reading stops while it's open |
| **Esc** | Close what's open, or go back to the library |

In the library:

| Key | Does |
| --- | --- |
| **← → ↑ ↓** | Move between books |
| **Return** | Open the book |
| **⌘O** | Import books |
| **⌘⌫** | Delete the book, to the Trash |
| **⌘,** | Settings |

- Capital letters work too.
- **j** and **k** pause the words, then step. At the edge of a chapter they stop. Stepping onto a status window shows it; step again to move past it.
- Switching to another window pauses reading and saves your place. It doesn't start again by itself; press **Space**.
- Each book remembers its own speed. The text size is remembered too.
- Deleting a book moves it to the Trash. Your EPUB file and your reading place are kept.
- A book from before v1.2 has no cover yet. Drop its EPUB on the window again and click **Replace**. Your place is kept.

## Settings and the watched folder

**⌘,** opens Settings: the speed a new book starts at, the library folder (changing it moves nothing), a slow start after a pause, and the minimap. Turn on **Watched folder** and pick one, and any new `.epub` put in it is imported by itself. Files already there when you switch it on are left alone.

## Working on it

| Command | Does |
| --- | --- |
| `scripts/test` | Runs the Rust and Swift tests |
| `scripts/build-app --install` | Builds the app and puts it in `~/Applications` |
| `scripts/rebrand` | Renames the project to Asteria; safe to run again |
| `scripts/prove-migration` | Proves the move from the app's old name loses nothing |
| `scripts/prove` | Re-runs the evidence in `PROOF.md` (about 14 minutes, opens the app) |
| `scripts/stress` | Stress tests: 30 minutes of reading, 10,000 random keys, bad files, missing folders (about an hour, opens the app) |
| `scripts/make-books DIR` | Writes the test EPUBs `scripts/stress` uses: 50 small books, one huge one, five broken ones, and the five in the film |
| `scripts/scan` | Checks every commit for secrets, books and home paths before a push |

- `src/` is the book compiler (Rust, no crates). `player/` is the app (SwiftUI and Core Text, no Xcode needed).
- Books and reading places live in `~/Library/Application Support/Asteria/`. Tests and stress runs use a folder of their own, never that one. The first launch brings the library across from the app's old name.
- [Spec](docs/superpowers/specs/2026-12-17-asteria-handover.md) · [Plan](docs/superpowers/plans/2026-12-17-asteria.md) · [Decisions](DECISIONS.md) · [Checks](CHECKS.md) · [Ideas](IDEAS.md)

## Licence

[MIT](LICENSE)
