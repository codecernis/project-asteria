# Attack-audit fixes: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Fix the eight faults in [docs/audit-2026-12-18.md](../audit-2026-12-18.md) and correct `PROOF.md`, without weakening anything the audit found sound.

**Architecture:** Four separate workstreams, each on its own files. They run in parallel, each in its own worktree off `fix/attack-audit`, then merge back. Every fault gets a test that fails before its fix.

**Tech Stack:** Rust 2024 with no crates (`src/`, `tests/`), Swift 6 / Swift Testing (`player/`), macOS `/usr/bin/unzip` and `/usr/bin/sips`.

**Spec:** Kyle's hand-off, quoted in full in the "Requirements" section below, plus `docs/audit-2026-12-18.md`.

## Requirements (Kyle's hand-off, 2026-12-18)

1. Path traversal (`epub.rs:269`, `inside()`): refuse chapter paths with `../` or that resolve outside the unpack root.
2. Unbounded cover extraction and decoding (`cover.rs:40`): strict byte limits before writing to temp, and pixel limits before macOS image tools.
3. False-positive advert stripping (`clean.rs:52`): `"She bought bread at the market."` is kept.
4. Edge boilerplate: only removed in the chapter start and end windows, never from the middle (`"No."`).
5. Linked chapter headings: keep the heading text, not "Untitled".
6. Absurd chapter index in `progress.json`: no crash, and no damaged file overwritten.
7. Negative paragraph index (−1): invalid packs fail the damage check.
8. Quit or close with dragged-in imports still queued: warn first.
9. `PROOF.md:5`: say the audit fixes landed after the last full proof run, so the drift and random-key figures are from the build before the audit.

Must keep: (a) fuzzing passes with no crash or hang; (b) `../` entries, link entries and zip bombs are still refused; (c) a damaged or unreadable `progress.json` is never overwritten; (d) no dangerous `rm -rf`, and no private data in history.

## Global constraints

- No new crates and no Swift packages. Rust edition 2024 as in `Cargo.toml`.
- Error text stays in the house style of the other errors in `src/epub.rs`: plain sentences ("This file is damaged.").
- Commits: conventional prefix, plain words, **no `Co-Authored-By` lines** (Kyle's rule).
- Never touch `~/Library/Application Support/Asteria`, `~/Downloads`, `~/Applications` or real books. Tests use temp folders.
- Don't run `scripts/build-app`, `scripts/prove`, `scripts/stress` or the GUI self-tests. They install the app or take over the screen.
- Test commands: Rust `cargo test --offline`; Swift `swift test --package-path player -Xswiftc -plugin-path -Xswiftc "$(xcode-select -p)/usr/lib/swift/host/plugins/testing"`; everything `scripts/test`.

## Decisions made here (copied into DECISIONS.md at the end)

| Call | Why |
| --- | --- |
| Paths are checked against the unpack root itself, not just `/` | An OPF in `OEBPS/` may point to `../Text/c1.xhtml`. That's legal, so `..` stays allowed while it stays inside |
| Covers are streamed out of the zip with `unzip -p` and cut off at 20 MB | The size in the zip's listing can lie. Reading the stream ourselves means nothing past the limit is ever written |
| Covers over 40 million pixels are skipped, and the book still imports | `sips -g` reads only the header. 40 MP is four times a 5000×2000 scan. A missing cover is better than a 3.6 GB spike |
| An advert line must contain a web address or a site name. `read at ` only counts when a domain-like word (`x.com`, `x.net`, `x.org`, `x.io`, `x.co`, or `www.`) follows it | That is what the rule was for. Plain English never trips it |
| Boilerplate lines are removed only among the first 5 and last 5 lines of each chapter, the same windows `boilerplate()` counted them in | The middle is story |
| Heading text is never thrown away as a link | Headings aren't navigation. A contents page has no headings worth keeping, and a book's contents chapter is already dropped elsewhere |
| A place's chapter and paragraph are clamped to the book before any arithmetic | They come from a file Kyle can edit. Clamping keeps the nearest real place |
| A chapter's first paragraph must start at word 0 | Otherwise words before it have no paragraph |
| Quit and window close ask "Keep importing" / "Quit" only when imports Kyle added by hand are waiting or running | Watched-folder files come back on the next launch (DECISIONS: "Watched files are only ticked off once…"), so they need no warning |
| `PROOF.md` is corrected, not re-proved | `scripts/prove` takes about 14 minutes and `scripts/stress` about 45, and both need the screen. Re-running them is left as Kyle's check |
| Not in this round: NaN `chapterFraction`, the re-import gap, double-queued watch files, `scripts/scan`'s narrow rules and `build-app`'s swap | They're the audit's "small" list. Kyle asked for the eight |

## Review focus

1. A legal EPUB with chapters in a sibling folder (`OEBPS/content.opf` → `../Text/c1.xhtml`) still imports. Task 1 has this test.
2. An EPUB whose cover is a normal 1600×2400 JPEG still gets its cover (the existing cover tests in `tests/import.rs` must stay green). Task 2.
3. Real adverts are still removed: `Read at www.example.com for more`, `Read latest chapters at novelsite.com`. Task 3.
4. Boilerplate at the edges is still removed (existing `src/clean.rs` test with "Sinnoa" / "Join us"). Task 4.
5. A place saved in a real book still resolves to the same word after the clamp. The existing `PositionTests` must stay green. Task 6.

---

## Stream A: EPUB safety (`src/epub.rs`, `src/cover.rs`, `tests/import.rs`)

### Task 1: Paths never leave the unpack root

**Files:** Modify `src/epub.rs`. Test in `tests/import.rs` and in the unit tests at the bottom of `src/epub.rs`.

**Interfaces:** Produces `fn inside(root: &Path, base: &Path, rel: &str) -> Option<PathBuf>`. `base` is `root` or a folder under it, and the result is `None` if it would climb above `root`. Every caller is updated: the OPF path (root `text_dir`, base `text_dir`), chapter files (root `text_dir`, base the OPF's folder), the zip-relative paths (root `""`), and page images (root `""`).

- [ ] **Step 1: Failing tests**
  - Unit: `inside(Path::new("/t"), Path::new("/t/OPS"), "../../etc/passwd") == None`; `inside(Path::new("/t"), Path::new("/t/OPS"), "../text/a.html") == Some("/t/text/a.html")`; `inside(Path::new(""), Path::new("OPS"), "../../x") == None`.
  - Integration `a_chapter_path_cannot_leave_the_book`: build an EPUB whose spine href is `../` × 12 plus the absolute path of a canary file in the test's temp folder. Import it with `--books`. It must fail with "This file is damaged.", and no file under the library may contain the canary text.
  - Integration `a_chapter_in_a_sibling_folder_imports`: OPF at `OEBPS/content.opf`, chapter at `Text/c1.xhtml`, href `../Text/c1.xhtml`. It must import.
- [ ] **Step 2:** `cargo test --offline` shows the new tests failing (the canary test imports and leaks).
- [ ] **Step 3:** Implement the new `inside`, popping only while the path is still below `root`.
- [ ] **Step 4:** `cargo test --offline`: all pass.
- [ ] **Step 5:** Commit `fix(epub): a chapter path can't leave the book`.

### Task 2: Covers are size-checked before they're written or decoded

**Files:** Modify `src/cover.rs` (and `src/epub.rs` only if a helper must become `pub(crate)`). Test in `tests/import.rs`.

**Interfaces:** `const MOST_COVER_BYTES: u64 = 20 << 20;` `const MOST_COVER_PIXELS: u64 = 40_000_000;` and `fn extract(zip: &Path, entry: &str, to: &Path) -> bool`, which runs `/usr/bin/unzip -p -P "" <zip> <literal entry>`, copies stdout to `to`, and stops, kills unzip and returns false past `MOST_COVER_BYTES`. `make` uses `extract` in place of `unzip`. `shrink` returns false when `w * h > MOST_COVER_PIXELS` (as u64), before any conversion.

- [ ] **Step 1: Failing tests** (in `tests/import.rs`, using its existing EPUB builder helpers)
  - `a_huge_cover_file_is_skipped`: the cover entry is 64 MB of zeros, stored deflated. The import succeeds with no cover, and the time is under 10 s. While importing, no file in the temp scratch grows past 21 MB. Run the import with `TMPDIR` set to a test folder, poll the largest file under it in a thread, and assert the maximum is ≤ 21 MB.
  - `a_cover_with_too_many_pixels_is_skipped`: a PNG header claiming 30000×30000. Make it with `sips` from a small PNG (`sips -z 30000 30000` is too slow, so write the PNG bytes directly: a valid IHDR at 30000×30000 with one compressed zero row-block is enough for `sips -g`). The import succeeds with no cover.
  - The existing cover tests stay green.
- [ ] **Step 2:** Run; the new tests fail.
- [ ] **Step 3:** Implement `extract` and the pixel check.
- [ ] **Step 4:** `cargo test --offline` passes. `cargo clippy --all-targets` shows no new warnings, and while you're in `epub.rs`, fix the existing `chunks_exact` warning at `src/epub.rs:86`.
- [ ] **Step 5:** Commit `fix(cover): never unpack or decode a cover past 20 MB or 40 million pixels`.

## Stream B: Text cleaning (`src/clean.rs`, `src/html.rs`)

### Task 3: Adverts need a web address

**Files:** Modify `src/clean.rs` (`is_notice`). Unit tests in `src/clean.rs`.

- [ ] **Step 1: Failing test** `ordinary_sentences_are_not_adverts`: `is_notice` is false for "She bought bread at the market.", "She liked to read at night.", "The thread at the hem came loose." It is true for "Read at www.example.com for more", "Read latest chapters at novelsite.com", "Support me on patreon.com/x", "https://example.com".
- [ ] **Step 2:** Run; the first three fail.
- [ ] **Step 3:** The `read at ` and `read latest` and `read more at` phrases count only when the line also holds a domain-like word (regex-free: a word containing `.com`, `.net`, `.org`, `.io`, `.co`, or starting `www.`). `http://`, `https://`, `www.`, `discord.gg`, `patreon.com`, `webnovel.com` alone still count. The 250-byte limit stays.
- [ ] **Step 4:** `cargo test --offline` passes.
- [ ] **Step 5:** Commit `fix(clean): "bread at the market" isn't an advert`.

### Task 4: Boilerplate is only removed at the edges

**Files:** Modify `src/clean.rs` (`chapter`). Unit test in `src/clean.rs`.

**Interfaces:** `chapter(blocks, boiler, keep_notes)` keeps its signature. Inside, a block is dropped as boilerplate only if it is one of the first `EDGE` or last `EDGE` Para/Heading lines of `blocks`, the same lines `boilerplate()` counts.

- [ ] **Step 1: Failing test** `boilerplate_in_the_middle_is_story`: 16 chapters, each 12 filler paragraphs ending in "Silence." and "No.". `boilerplate()` contains "No.". Then a chapter of 12 fillers with "No." as paragraph 6 keeps that "No.", and a chapter with "No." as its last line loses it.
- [ ] **Step 2:** Run; it fails.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** `cargo test --offline` passes, including the existing Sinnoa/Join us test.
- [ ] **Step 5:** Commit `fix(clean): repeated lines are only cut at a chapter's edges`.

### Task 5: Linked headings are kept

**Files:** Modify `src/html.rs` (`flush` in `blocks`). Unit test in `src/html.rs`.

- [ ] **Step 1: Failing test** `a_heading_that_is_a_link_is_kept`: `blocks(r#"<h1><a href="toc.html">Chapter 1</a></h1><p>Hello there friend.</p>"#, false)` gives `[(Heading, "Chapter 1"), (Para, "Hello there friend.")]`. A paragraph that is all link is still dropped: `<p><a href="next.html">Next chapter</a></p>` gives nothing.
- [ ] **Step 2:** Run; it fails.
- [ ] **Step 3:** In `flush`, the all-link rule applies only when `heading` is false.
- [ ] **Step 4:** `cargo test --offline` passes.
- [ ] **Step 5:** Commit `fix(html): a chapter heading that's a link keeps its text`.

## Stream C: Player safety (`player/Sources/PlayerCore/Position.swift`, `Pack.swift`)

### Task 6: An absurd place can't crash the player

**Files:** Modify `player/Sources/PlayerCore/Position.swift` (`resolve`). Test: create `player/Tests/PlayerCoreTests/AbsurdPlaceTests.swift`. The repro tests in `.claude/worktrees/agent-aa9e9545bbe46703c/player/Tests/PlayerCoreTests/AuditCoreTests.swift` (`auditHugeChapterIndexInPlace`, `auditMinChapterIndexInPlace`, `auditMinParagraphInPlace`, `auditHugeWordInPlace`) show the setup. Port them with clearer names.

- [ ] **Step 1: Failing tests** `aHugeChapterNumberResolvesToTheNearestChapter` (chapter `Int.max` → the last chapter), `aNegativeChapterNumberResolvesToTheFirst` (`Int.min` → chapter 0), `anAbsurdParagraphNumberDoesntCrash` (paragraph `Int.min` and `Int.max` → a valid token), `anAbsurdWordNumberDoesntCrash` (word `Int.max` and `Int.min`). Each asserts `resolve` returns a chapter in range and a token in range.
- [ ] **Step 2:** Run each with `--filter`. They crash (signal 5) before the fix.
- [ ] **Step 3:** At the top of `resolve`, clamp `chapter` to `0...count-1` and `paragraph` to `0...Int(Int32.max)`, then use the clamped values everywhere. `token(in:paragraph:)` must not overflow on `word` either.
- [ ] **Step 4:** All Swift tests pass, including `PositionTests`.
- [ ] **Step 5:** Commit `fix(player): a place with absurd numbers finds the nearest real one`.

### Task 7: Words before the first paragraph are refused

**Files:** Modify `player/Sources/PlayerCore/Pack.swift` (`Chapter.addUp`). Test: `player/Tests/PlayerCoreTests/DamageTests.swift`.

- [ ] **Step 1: Failing test** `aChapterWhoseFirstParagraphStartsLateIsRefused`: chapter JSON with two tokens whose paragraph is −1, then paragraph 0 starting at token 2. Decoding `Chapter` throws. (See `auditNegativeParagraphPassesDecoding` in the agent's file.)
- [ ] **Step 2:** Run; it decodes, so the test fails.
- [ ] **Step 3:** `addUp` also requires `paragraphs[0].start == 0`.
- [ ] **Step 4:** All Swift tests pass.
- [ ] **Step 5:** Commit `fix(player): a chapter must start with a paragraph`.

## Stream D: Quitting with imports waiting (`player/Sources/Asteria/`, one new PlayerCore file)

### Task 8: Ask before quitting away hand-added imports

**Files:** Create `player/Sources/PlayerCore/QuitCheck.swift` and test `player/Tests/PlayerCoreTests/QuitCheckTests.swift`. Modify `player/Sources/Asteria/Importer.swift` (add `let watched: Bool` to `Job`, default false; `add(_:replacing:watched:)`), `player/Sources/Asteria/AppModel+Watch.swift` (watch-folder adds pass `watched: true`), and `player/Sources/Asteria/main.swift` (`applicationShouldTerminate` and `windowShouldClose`).

**Interfaces:** in PlayerCore:
```swift
public enum QuitCheck {
    /// nil when quitting loses nothing; otherwise the alert's message.
    public static func warning(handAdded unfinished: Int) -> String?
}
```
The message is exact: one → "A book is still importing. Quit anyway, and it won't be added."; n > 1 → "\(n) books are still importing. Quit anyway, and they won't be added." Buttons: "Keep Importing" (default) and "Quit". `windowShouldClose` asks the same thing, because closing the window quits.

- [ ] **Step 1: Failing test** `QuitCheckTests`: `warning(handAdded: 0) == nil`, `warning(handAdded: 1)` is the exact one-book text, `warning(handAdded: 3)` is the exact three-book text.
- [ ] **Step 2:** Run; it doesn't compile.
- [ ] **Step 3:** Implement `QuitCheck`, then wire it up. `Importer` exposes `var unfinishedByHand: Int`, the count of jobs with `!watched` and state waiting or running. `AppDelegate.applicationShouldTerminate` returns `.terminateCancel` when the alert is answered "Keep Importing". With `--selftest` running, never show the alert, so self-tests aren't blocked.
- [ ] **Step 4:** `scripts/test` passes, and `swift build --package-path player` builds the app target.
- [ ] **Step 5:** Commit `fix(app): ask before quitting away books still importing`.

## Orchestrator tasks (lead, not subagents)

### Task 9: Merge, verify, docs

- [ ] Merge streams A, B, C and D into `fix/attack-audit` in that order. Re-run `scripts/test` after each merge.
- [ ] Re-run the attack repros: the canary EPUB (`/private/tmp/claude-501/s/270708077225/scratchpad/verify`) must now fail as damaged with no leak. The 4 GB cover bomb (`scratchpad/epub/cvbomb.epub`) must import fast without a 4 GB temp file. `scratchpad/epub/cvhuge.epub` must import without a multi-GB `sips`.
- [ ] Invariant (a): the parser fuzzer at `scratchpad/parser`, run with n = 1,100,000, gives `bad=0 slow=0`.
- [ ] Invariant (b): the existing zip-slip, link and bomb tests in `tests/import.rs` pass.
- [ ] Invariant (c): `DamageTests` pass.
- [ ] Invariant (d): `scripts/scan` gives CLEAN, and `git diff main --stat -- scripts` shows no script changes.
- [ ] Prove each new test fails on the old code: check out `docs/audit-2026-12-18`'s source into a temp worktree, copy in the new tests, and run them. They must fail or crash.
- [ ] Build the app (`swift build -c release --package-path player`). Kyle checks the quit alert on screen: unticked in PROOF.
- [ ] Docs: PROOF.md (fix line 5, add an "Attack-audit fixes" section with evidence), CHECKS.md (one row per fault), DECISIONS.md (the table above), STATUS.md, `docs/audit-2026-12-18.md` (mark each fault fixed), the daily note.
- [ ] An adversarial Sonnet reviewer checks requirements 1–9 and invariants a–d against `git diff main`. Fix whatever it confirms, at most 4 rounds.
- [ ] `git status` clean.
