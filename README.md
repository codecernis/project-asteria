# Speed Reader

Reads EPUB webnovels one word at a time, in a fast native Mac app.

## How to use it

1. Add a book: `kyle-cli book import ~/Downloads/<book>.epub`
2. Open **Speed Reader** from `~/Applications` and click a book, or use ↑ ↓ and Return.
3. Read with the keys below. Click or drag on the strip at the right (the minimap) to jump to a word.
4. Status windows pause the words and move on by themselves. Tap **Space** to skip one, hold it to keep it open.
5. Quit whenever you like. It reopens at the same word, even if you import the book again.

| Key | Does |
| --- | --- |
| **Space** | Play or pause |
| **←** | Back one sentence |
| **↑ ↓** | Speed up or down by 25 wpm |
| **h** / **l** | Previous or next chapter |
| **j** / **k** | Back or forward one word |
| **m** | Show or hide the minimap |
| **Esc** | Back to the library |

- Capital letters work too. **[** and **]** no longer do anything.
- **j** and **k** pause the words, then step. At the edge of a chapter they stop. Stepping onto a status window shows it; step again to move past it.
- The minimap is a strip of the whole chapter. The red mark is where you are. It dims while playing.

## Working on it

| Command | Does |
| --- | --- |
| `scripts/test` | Runs the Rust and Swift tests |
| `scripts/build-app --install` | Builds the app and puts it in `~/Applications` |
| `scripts/prove` | Re-runs all the evidence in `PROOF.md` (about 12 minutes, opens the app) |

- `src/` is the book compiler (Rust, no crates). `player/` is the app (SwiftUI and Core Text, no Xcode needed).
- Books and reading places live in `~/Library/Application Support/SpeedReader/`.
- [Spec](docs/superpowers/specs/2026-12-16-speed-reader-design.md) · [Plan](docs/superpowers/plans/2026-12-16-speed-reader.md) · [Decisions](DECISIONS.md) · [Checks](CHECKS.md) · [Ideas for v2](IDEAS.md)
