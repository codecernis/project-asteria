# Speed Reader — Pilot Handover for Claude Code

Owner: Kyle · Written: 2026-12-16 · Saved here from Kyle's handover message. Section numbers match the original; section 3's comparison table is condensed.

## 1. Why this exists

1. **The app.** A fast, snappy, pretty RSVP speed reader for Kyle's own EPUB webnovels. RSVP means words flash one at a time at a fixed spot, with one "anchor" letter highlighted.
2. **The workflow pilot.** Kyle hands Claude an idea, Claude takes it all the way to *done*, proves it, and Kyle just uses the result. Kyle's time: about 2 minutes to approve this doc, about 5 to try the result.

**Finishing matters more than features.** A small app that is done and proven beats a big one that is 80% there.

## 2. Goals, non-goals, anti-goals

**Goals**
- Import an EPUB once, then read it in a native Mac app at 300+ wpm with smooth, drift-free timing.
- Feels instant: quick launch, keys respond on the next frame.
- Looks good: dark theme, canvas-drawn word, red anchor letter.

**Non-goals (v2 or later, do not build)**
- iPhone app, cross-device resume, sync of any kind.
- Hold-to-slow-down, break reminders, slowing down on rare words.
- Showing 2–3 words at once, streaks, stats, training drills, accounts.

**Anti-goals (failure even if it technically works)**
- Timing that stutters or drifts.
- The anchor letter jumping sideways between words.
- Status windows flashed word by word.
- Scope creep: new ideas go in `IDEAS.md`, not in the code.

## 3. Approach

Chosen: **A, Rust book compiler (CLI) + native SwiftUI Mac player.** Rejected: Rust only via Tauri (less crisp), all Swift (clumsy for text cleaning), Python + PWA (superseded).

Decided by Kyle: native speed, and a Mac-only pilot. Claude's calls: approach A, and status windows as auto-advancing cards (5.4).

## 4. Part 1 — Book compiler (Rust)

**Command:** `kyle-cli book import <file.epub>`, in the existing `kyle-cli` namespace. Read `~/config-kyle-osx` and follow its conventions before choosing where the code lives.

**Output:** one versioned "book pack" per book in `~/Library/Application Support/SpeedReader/books/`. Compact JSON or MessagePack, with a `format_version` field.

**Cleaning rules** (from an extraction spike on Kyle's real books):
- Strip repeated boilerplate (translator notes, site watermarks, "read at…" lines).
- Remove footnotes and footnote markers.
- Split glued dashes (`word—word` becomes two tokens with a dash pause).
- Keep long sound-effect words (e.g. "Kyaaaah!") but cap their display time.
- Detect bracketed system messages (`[Skill Acquired]`) and multi-line status windows.

**Token tags:** `normal`, `system` (one-line bracket message), `message`, `title`, `pause`, and `card` (a whole status window as one block).

**Per token, precompute:** text, tag, anchor letter index, duration weight, and sentence / paragraph / chapter IDs.

**Anchor letter index by word length (letters):** 1 → 0, 2–5 → 1, 6–9 → 2, 10–13 → 3, 14+ → 4.

**Timing formula:** `ms = 60000 / wpm × L × P`
- L = 1.0 for words of ≤ 5 letters, +0.1 per extra letter, capped at 1.8
- P = 1.5 after `,` · 1.8 after `; : — …` · 2.2 after `. ! ?` · 2.8 at a paragraph end
- Chapter end: a pause of about 6× a normal word. Titles: 2.5×.

**Stable positions:** a reading position must survive re-importing the same book after the cleaner changes. Store chapter index + paragraph index + word offset + a short hash of the paragraph text, and fall back to the nearest match.

## 5. Part 2 — Mac player (SwiftUI)

### 5.1 Screens
- **Library:** lists the imported books, with title and progress. Clicking a book resumes it.
- **Reader:** one word centred, anchor letter in red at a fixed pixel spot, a thin progress bar, and "time left in chapter".

### 5.2 Controls (keyboard first)
| Key | Action |
|---|---|
| Space | Play / pause |
| ← | Rewind one sentence |
| ↑ / ↓ | Speed ±25 wpm (default 300) |
| [ / ] | Previous / next chapter |
| Esc | Back to library |

### 5.3 Features in v1
1. **Rewind by sentence.**
2. **Context peek:** on pause, the surrounding paragraph fades in with the current word highlighted.
3. **Ramp-up after resume:** starts slower and reaches full speed over a couple of seconds. Exact curve is the builder's call.
4. **Smart timing** from the precomputed weights.
5. **Progress bar and time left in the chapter.**
6. **Resume** where you left off, saved locally.

### 5.4 Status windows
When a `card` token comes up, the flashing pauses and the whole status window appears as a card in place. The card **moves on by itself** after a time proportional to its length; the exact formula is the builder's call. Space skips it, and holding Space keeps it open. One-line `system` messages still flash word by word in a different colour.

```
  ┌─────────────────────────┐
  │ [Skill Acquired]        │
  │  Spirit Vision  Lv.1    │
  │  ▓▓▓▓▓▓░░░░  4s         │
  └─────────────────────────┘
```

### 5.5 Rendering and timing
- Draw the word yourself (Core Text or Canvas). Measure the width of the text before the anchor letter so the anchor sits at exactly the same x every time, even with a proportional font.
- Schedule against an absolute clock (the display link). Never chain sleeps, so errors don't add up.
- Font: Literata or Atkinson Hyperlegible, medium weight. Theme: Catppuccin Mocha, red anchor.

## 6. Prerequisites (Kyle's steps)
- Install **Xcode**; Claude Code asks Kyle rather than attempting it. (Not needed in the end, see `DECISIONS.md`.)
- Rust via the kyle-osx toolchain (`rustup`).
- Test books: Kyle's EPUBs in `~/Downloads` (Lord of Mysteries, Circle of Inevitability, I'm an Infinite Regressor, ORV Side Story).

The app runs locally with ad-hoc signing. No Apple developer account is needed.

## 7. Definition of done

Claude Code may only call this done when **every** item below is shown to pass, with evidence.

**Compiler**
- [x] All 4 test books import without errors; import time is logged for each.
- [x] Unit tests: anchor index, timing formula, dash splitting, footnote removal, system-message and card detection.
- [x] A sample of 3 cleaned chapters per book is saved as readable text for Kyle to spot-check.
- [x] Re-importing a book after a cleaner change keeps a saved position within the same paragraph (test).

**Player**
- [x] Cold launch to library in under 1 second (measured).
- [x] At 300 and 600 wpm over 2 minutes, measured word timing drifts less than 1% from the formula (test or log).
- [x] The anchor letter's x position is identical across 1,000 consecutive words (pixel check).
- [x] Every key in 5.2 works. A status window shows as a card and auto-advances.
- [x] Quitting and reopening resumes at the same word.

**Proof package for Kyle**
- [x] A short screen recording of reading, rewinding, pausing (context peek) and a status card.
- [x] Test results and the checklist above, ticked, in `PROOF.md`.
- [x] A 5-line "how to use it" in `README.md`.

## 8. Workflow rules for this pilot
1. **Don't ask Kyle anything you can decide.** Make the call, note it in `DECISIONS.md`, and move on. Only ask about things that change what gets built and that this doc doesn't answer.
2. **Prove it, don't claim it.** "Done" means the section 7 evidence exists.
3. **Every correction becomes a check.** When Kyle says "fix X", add a test or check so X can't come back, and log it in `CHECKS.md`.
4. **No scope creep.** Ideas, Claude's or Kyle's, go in `IDEAS.md` for v2.
5. **Hand-off message:** one short summary of what shipped, the calls made, and what Kyle should try first.

## 9. Left to the builder
Repo name and location (follow the kyle-osx conventions), the pack format, the card timing formula, the ramp-up curve, the exact Mac app structure, and the app's name. A placeholder is fine; Kyle can rename it.
