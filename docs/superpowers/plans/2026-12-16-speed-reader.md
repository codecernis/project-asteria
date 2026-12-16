# Speed Reader Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Steps use checkbox syntax.

**Goal:** Import an EPUB once, then speed-read it in a fast native Mac app.
**Architecture:** A dependency-free Rust CLI turns an EPUB into a "book pack": a folder with `book.json` plus one JSON file per chapter. A SwiftPM package holds `PlayerCore` (packs, positions, scheduling; no UI) and the `SpeedReader` app (SwiftUI shell, Core Text word view on a display link). They share only the pack format.
**Tech Stack:** Rust stable, std only. Swift 6 / SwiftUI / Core Text via the Command Line Tools, no Xcode. Python stdlib for the `kyle-cli book` wrapper.
**Spec:** `docs/superpowers/specs/2026-12-16-speed-reader-design.md`

## Global Constraints
- Anchor by letters: 1→0, 2–5→1, 6–9→2, 10–13→3, 14+→4.
- `ms = 60000 / wpm × L × P`. L = 1.0 up to 5 letters, +0.1 per extra, cap 1.8. P = 1.5 `,` · 1.8 `; : — …` · 2.2 `. ! ?` · 2.8 paragraph end. Chapter end ≈ 6×. Titles 2.5×.
- Tags: `normal system message title pause card`. Packs carry `format_version`.
- Packs go in `~/Library/Application Support/SpeedReader/books/`; `SPEEDREADER_HOME` overrides the root so tests never touch Kyle's data.
- Default 300 wpm, ±25. Absolute clock only, no chained sleeps. Catppuccin Mocha, red anchor.
- No downloads, no Xcode, no pushes. New ideas go in `IDEAS.md`.

## Review Focus
1. Mac sleeps or the window stalls mid-read → the reader rebases; it must not race through missed words.
2. A word wider than the window → it shrinks; the anchor stays put.
3. A saved chapter no longer exists after re-import → clamp to the nearest; never crash.
4. The EPUB is missing, not a zip, or has no readable chapters → one clear error, and no half-written pack.
5. Anchor offsets on quoted, accented or emoji words → the same letter in Rust and Swift (offsets count Unicode scalars).

## Pack format (the contract)
- `books/<id>/book.json`: `{format_version:1, id, title, author, source, imported_at, chapters:[{title, words, weight, cards}]}`
- `books/<id>/chapters/NNNN.json`: `{format_version:1, title, paragraphs:[{start, hash}], tokens:[[text, tag, anchor, weight, sentence, paragraph, glue]]}`
- `anchor` is a Unicode scalar offset. `glue` 1 means no space before the next token. Card text keeps `\n`. Paragraph 0 is the title.
- `id` = slug of title + short hash of title and author, so a re-import replaces the same book.

### Task 1: Compiler core
**Files:** `src/{lib,token,html,clean}.rs`
**Produces:** `anchor_index(&str)->usize`, `length_factor(usize)->f64`, `pause_factor(&str,bool)->f64`, `html::blocks(&str)->Vec<Block>`, `clean::chapter(...)`, `token::tokenize(...)`
- [ ] Failing tests for: every anchor and length boundary; each pause class, including punctuation inside closing quotes; `word—word` → 2 tokens; footnote asides, noterefs and `¹` gone; `[Skill Acquired]` → system; `「…」` → message; fieldset, `div.box` and plain `[Status]` + `Key: value` runs → one card; repeated edge lines removed, but a repeated "Bang!" mid-chapter kept.
- [ ] Implement; `cargo test` passes; commit.

### Task 2: EPUB → pack, CLI, `kyle-cli book`
**Files:** `src/{epub,pack,json,main}.rs`, `tests/import.rs`; config repo: `scripts/kyle_cli_book.py`, `scripts/kyle-cli`, `tests/test_book.py`, `KYLE-CLI.md`, `docs/STATUS.md`
- [ ] Failing tests: a tiny EPUB imports; a bad file errors and leaves no pack; re-import replaces it cleanly.
- [ ] Implement with `/usr/bin/unzip` into a temp folder, writing to a temp folder then renaming. Commands: `import <epub>... [--keep-notes]`, `list`, `sample <id> <chapter>...`.
- [ ] Import all real books, log times, save 3 sample chapters each, read them and fix what's wrong; each fix gets a test.

### Task 3: PlayerCore
**Files:** `player/Package.swift`, `player/Sources/PlayerCore/{Pack,Position,Schedule,Reader}.swift`, `player/Tests/PlayerCoreTests/`
**Produces:** `Library`, `Chapter`, `Position.resolve`, `Schedule` (a pure clock: `advance(to:)`), `Reader` (cursor, rewind, chapters, speed, card hold/skip, time left).
- [ ] Failing tests: drift under 1% over a simulated 2 minutes at 300 and 600 with 60 and 120 Hz ticks; a stall rebases; ramp reaches 1.0 at 2 s; rewind; chapter jumps; card timing, skip and hold; a position survives a moved and an edited paragraph and a missing chapter.
- [ ] Implement; tests pass; commit.

### Task 4: App
**Files:** `player/Sources/SpeedReader/*.swift`, `scripts/{build-app,test}`
- [ ] Library, reader, word view, context peek, card, keys, resume; `.app` bundle with ad-hoc signing.
- [ ] Self-test modes on the real window: `--selftest timing|anchor|keys`, `--launch-log`.

### Task 5: Proof
- [ ] Every section 7 item measured; `PROOF.md`, `README.md`, recording; a fresh-eyes review of the diff.
