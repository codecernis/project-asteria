# Status

Status: waiting

Summary: A Mac speed reader for webnovels.

Read this first. Evidence is in [PROOF.md](../PROOF.md), reasons in [DECISIONS.md](../DECISIONS.md).

## Now

**Rebuilt in Rust and Slint** on 2026-12-30, and merged into `main` on Kyle's word the same day, with the GTK Linux version and the Windows plan. It's installed as `~/Applications/Asteria.app`, version 2.0.0-dev, on his word too. The Swift app, v1.1.0, is kept beside it as `Asteria 1.1.app`. Nothing new is released: the published download is still 1.0.1. Evidence: [PROOF.md](../PROOF.md). Progress and differences: [RUST.md](RUST.md). [Handover](superpowers/specs/2026-12-30-rust-handover.md).

- **Works on the Mac:** everything the Swift app does, on the same library. The red letter stays within 0.062 pt, no more words are late than in Swift, a 30-minute read keeps its memory flat, and imports are byte for byte the same.
- **Works on Linux, on hidden screens only:** the same app, one file with an installer. Nobody has seen it on a real desktop.
- **Doesn't, or not shown:** scrolling a full library on Wayland drops a frame now and then in the virtual machine. The Intel/AMD file has only run emulated, too slowly to pass every test. Dragging a book in, VoiceOver and a real Linux screen haven't been tried by anyone.
- **Kyle, try first:** open Asteria (now the blue star), read a chapter at the usual speed, then drag a book in. It's the same library, so the books and places are the same. To go back, quit it and open `Asteria 1.1`. The menu bar says "Asteria Rust". `scripts/build-app --install` would put the Swift app back in its place.
- Then: whether the Swift app can go for good. Friends' Linux files would come from here too.
- Known difference: a title starting with `…` or a Roman-numeral sign may sort in another place. The rest are in RUST.md.

Before that: **v1.1.0 is on `main` and pushed to GitHub**, not released: pacing, status window and nod-off settings, a way back (**b**), four themes, a new Settings window and animations. Notes: [release-notes-v1.1.md](release-notes-v1.1.md). Design: [2026-12-23-premium-design.md](superpowers/specs/2026-12-23-premium-design.md). Kyle was asleep, so the design calls are the builder's, listed in [DECISIONS.md](../DECISIONS.md) for him to veto.

Before that: **v1.0.2**, never released by itself. The cleaner now knows status windows in tables, `<pre>` blocks and plain `Name: value` lines. Repeated words blink, and Space after a break starts the sentence again. Notes: [release-notes-v1.0.2.md](release-notes-v1.0.2.md). `scripts/prove` passed in full on it, 34 of 34; `scripts/stress` hasn't been run on it.

**v1.0.1 is released** on GitHub, with a zip to download: `main` and the tag `v1.0.1` are pushed. It fixes the second audit's three small faults, adds a download (`scripts/build-app --zip`) and rewrites the README's opening around webnovels. Notes: [release-notes-v1.0.1.md](release-notes-v1.0.1.md).

Before that: **v1.0.0**, the first public release: `main` and the tag `v1.0.0` are pushed and the release page uses [release-notes-v1.0.md](release-notes-v1.0.md). Tests, scan, clippy, and `scripts/prove` and `scripts/stress` in full all passed on it.

Before that: **v1.3 is done: the app is called Asteria.** It's installed in `~/Applications`, on `main`, and on GitHub as the public repo `codecernis/project-asteria`. Kyle's library, places and settings moved across, and every file was checked.

## Open

- **Linux version in Swift and GTK, on `main` since 2026-12-30.** The whole app works on hidden test screens, and `linux/pack` makes the file for friends: `dist/asteria-linux-x86_64.tar.gz`. Evidence and what isn't shown: [PROOF.md](../PROOF.md). The final Intel/AMD file is built and passes its install test (2026-12-25), and so do the Mac's tests. `scripts/scan` is clean. The Intel/AMD file is on a temporary private repo, `asteria-linux-test`, for the first tester (2026-12-25); each tester has to be invited, and it's to be deleted once testing is over. Open: `scripts/prove` on the Mac when Kyle is away, and a friend's word on a real screen.
- **Waiting on Kyle's friend to test the Linux version (since 2026-12-26).** The 1.1 release is on hold until then. Needed from them: their system, refresh rate, Wayland or X11, and whether a chapter reads smoothly.
- **Releasing 1.1 with Linux.** The [release notes](release-notes-v1.1.md) and the README's download steps are on `main`. `main` was pushed before the release, so the README says the Linux file isn't out yet: take that out when it is. In order, each on Kyle's word where it merges, pushes or publishes:
  1. A tester's word on a real screen. Then change "only tested on pretend screens" in the README and the notes.
  2. `scripts/prove` and the 30-minute read in `scripts/stress`, with Kyle away.
  3. If any code changed, build and test the Linux file again.
  4. `scripts/build-app --zip` for `Asteria-1.1.0.zip`, then `scripts/scan`.
  5. Tag `v1.1.0`, push, and publish with both files: the zip and `asteria-linux-x86_64.tar.gz`.
  6. Download both and compare them with the tested ones. Delete the test repo once testing is over.
- **Basically done besides porting** (Kyle, 2026-12-30). Kyle intends to move Asteria onto one Rust stack with Hestia later. Before building for Windows, test whether that stack can place words exactly: a yes could replace the Windows plan below. See `~/developer/project/hestia/docs/DESIGN.md`.
- **Windows 11 version: planned, nothing built.** Kyle will test on his own desktop after his holiday. It's for anyone, unsigned, with no Windows 10. The plan is [2026-12-26-windows-design.md](superpowers/specs/2026-12-26-windows-design.md) on `main` since 2026-12-30, as a plan only. **On hold until Kyle is back from holiday (his word, 2026-12-26): create and push nothing before then.** Next is phase 1, a throwaway proof on a rented GitHub machine, which needs his yes to a temporary private repo, `asteria-windows-test`. Read from the code, not tried on Windows:
  - The shared Swift (about 3,300 lines) and the GTK screens (about 3,700, tests included) are the parts to reuse. A web search found nobody showing Swift with GTK 4 on Windows, so that has to be proven first.
  - Has to change in the app: how GTK runs Swift's main queue (`Linux/Desktop.swift`), the library lock (`SingleInstance.swift`), loading the fonts, the quit signals and the home folder.
  - Has to change in the importer: it runs `/usr/bin/unzip` and `/bin/kill`, and makes a Unix link in `epub.rs`. Covers need the Linux way.
  - This Mac has Docker for Linux but no Windows machine to build or test on.
- Kyle: try 1.1 and veto what he doesn't like.
- Going back from 1.1 to 1.0.2 drops the new settings the next time it saves.
- The 30-minute read in `scripts/stress` hasn't finished on 1.1: about 24 good minutes, then the Mac was closed. Kyle accepted that for the merge. Run it again before a release.
- What the reviews found and 1.1 didn't build is ranked in [IDEAS.md](../IDEAS.md). First: new chapters of a book that's still coming out.
- Kyle: his five books date from 2026-12-17, before the lost-dialogue fix and 1.1's lone-mark fix. Their EPUBs moved to `~/Documents/Books`: drop them on Asteria and choose Replace, or use Re-import, which asks for the file.
- The speed setting counts plain words. Pauses and long words add time, so 400 is about 300 to 320 real words a minute in his books. Say so in the README, or show the real speed? Not decided.
- Kyle: download the published zip once in a browser and try the **Open Anyway** steps. They come from how macOS 15 and later treat apps that aren't notarised; nobody has tried them on this zip.
- Market research: [market-2026-12-18.md](market-2026-12-18.md). Nothing decided from it yet.
- Attack audit, 2026-12-18: five agents found 8 faults worth fixing, the worst a hostile EPUB copying any readable file into a book. See [audit-2026-12-18.md](audit-2026-12-18.md). All eight fixed, merged into `main` and installed on 2026-12-18. The quit alert was checked on screen. Ten chapters of his books get lost dialogue back once they're imported again.
- Kyle: a week of reading. He opened Asteria on 2026-12-18 and the books and places were there.
- `kyle-cli book` is on the unmerged branch `feat/asteria` in `config-kyle-osx`. Merging it is Kyle's call.
- The old library and the old app are in the Trash. Empty it once Asteria has proved itself.
- The history from before the co-author lines came out is in `~/developer/project/asteria-before-credit-removal-2026-12-17.bundle` (12 MB). Delete it when it's no longer wanted.
- The history from before the GitHub clean-up is in `~/developer/project/asteria-original-history-2026-12-17.bundle` (46 MB). It holds the old film with real book pages, so don't upload it. Delete it when it's no longer wanted.

## Timeline

| When | What |
| --- | --- |
| 2026-12-16 | v1: compiler and player (`feat/pilot`) |
| 2026-12-16 | v1.1: minimap and H J K L, accepted by Kyle (`feat/minimap`) |
| 2026-12-16 | v1.2 started (`feat/v1.2`, on top of v1.1) |
| 2026-12-17 | v1.2 built and stress-tested; a whole-branch review found ten faults, all fixed; the library grid redrawn for smooth scrolling |
| 2026-12-17 | Scrolling measured on the new grid: no dropped frames. Everything but the 30-minute read run again, v1.2 installed |
| 2026-12-17 | `main` created from `feat/v1.2`, on Kyle's yes. v1 and v1.1 are in it too |
| 2026-12-17 | v1.3: renamed Asteria, new icon. Old commits cleaned of book pages and home paths before the first push. A whole-branch review found 16 faults, all fixed. Kyle's library moved and checked; pushed to GitHub |
| 2026-12-17 | The random-key stress test passed with the screen unlocked. That was v1.3's last open check, apart from Kyle's own |
| 2026-12-17 | Books from before v1.2 showed no covers until they were imported again. Kyle did that; all five have one |
| 2026-12-17 | On Kyle's word: repo renamed `project-asteria`, co-author lines taken out of the commits, then made public. Commit ids changed |
| 2026-12-17 | MIT licence added |
| 2026-12-17 | README and repo description rewritten in Kyle's voice, with a demo GIF cut from the film |
| 2026-12-17 | An outside audit checked claim by claim. Six groups of faults fixed on `fix/audit`, the rest turned down with reasons ([DECISIONS.md](../DECISIONS.md)) |
| 2026-12-18 | On Kyle's yes: `fix/audit` merged into `main` and the app installed. The installed copy was checked against the build and the fixes |
| 2026-12-18 | Kyle checked his books and places in the installed app. Pushed to GitHub on his word |
| 2026-12-18 | Second audit of the audit fixes: `scripts/test` (Rust and 143 Swift tests) and `scripts/scan` pass; four small faults noted under Open |
| 2026-12-18 | Attack audit by five agents: 8 faults worth fixing, none fixed yet ([audit-2026-12-18.md](audit-2026-12-18.md)) |
| 2026-12-18 | The eight fixed on `fix/attack-audit` by four streams built in parallel, each fix shown to be needed by its own test. Plan in [plans/2026-12-18-audit-fixes.md](plans/2026-12-18-audit-fixes.md) |
| 2026-12-18 | On Kyle's yes: `fix/attack-audit` merged into `main` and installed. The installed copy matches the build, has the quit alert, and refuses the escape EPUB. Pushed to GitHub on his word |
| 2026-12-18 | v1.0 prepared on `release/v1.0`: version 1.0.0, release notes, the pre-v1.2 README line out. `scripts/prove` (33 rows) and `scripts/stress` (8 rows) pass in full for the first time since the audit fixes. Not merged, tagged or pushed |
| 2026-12-18 | On Kyle's word: `release/v1.0` merged into `main`, tagged `v1.0.0`, pushed, and published as the GitHub release "Asteria 1.0" |
| 2026-12-18 | Market landscape by four separate research agents, cross-checked: weak demand for "read faster", the one real edge is webnovel cleaning. In [market-2026-12-18.md](market-2026-12-18.md) |
| 2026-12-21 | v1.0.1 built on `release/v1.0.1`: three audit faults fixed test-first, a release zip, README opening rewritten. Tests, clippy and scan pass; Kyle's five books import exactly as before |
| 2026-12-21 | `scripts/prove` passed in full on v1.0.1, 33 of 33 rows |
| 2026-12-21 | On Kyle's word: `release/v1.0.1` merged into `main`, tagged `v1.0.1`, pushed, and published as "Asteria 1.0.1". The public zip was downloaded and matches the tested one |
| 2026-12-23 | A review by a newer model found the cleaner missing common webnovel markup. Fixed test-first on `fix/cleaner-gaps`, version 1.0.2. Not merged, installed or released |
| 2026-12-23 | On Kyle's word: `fix/cleaner-gaps` merged into `main` and installed. Looking at it on screen showed very long cards running off the window; fixed on `fix/tall-cards`, merged and installed again |
| 2026-12-23 | Reading review: repeated words look frozen, and three smaller finds. Measured on Kyle's five books, nothing built |
| 2026-12-23 | Repeated words blink and a break starts the sentence again, on `feat/reading-feel`. `scripts/prove` passes, 34 of 34. Three agents reviewed the rest; finds in IDEAS |
| 2026-12-23 | On Kyle's word: `feat/reading-feel` merged into `main` and installed. The installed copy matches the build and passes the blink check; reading places unchanged |
| 2026-12-23 | v1.1.0 built on `feat/premium` after four agents looked at reading, settings, looks and motion. `scripts/prove` passes, 35 of 35; `scripts/stress` passes 7 rows of 8, and Kyle accepted the unfinished 30-minute read. Merged into `main` on Kyle's word. Not installed or pushed |
| 2026-12-23 | On Kyle's word: `docs/market-2026-12-18` merged into `main`. Not pushed |
| 2026-12-23 | On Kyle's word: 1.1.0 installed. The installed copy matches the build and opens a clone of his library; his places and settings are unchanged |
| 2026-12-23 | Kyle didn't like the key hints in 1.1: now one plain row, no boxes, on `fix/one-row-hints`. A key pressed right after the chapter list closes no longer gets lost. The self-tests for both pass; `scripts/prove` in full wasn't run again. Not merged or installed |
| 2026-12-23 | On Kyle's word: `fix/one-row-hints` merged into `main` and installed, still as version 1.1.0. The installed copy matches the build; his places and settings are unchanged. Not pushed |
| 2026-12-23 | On Kyle's word: `main` pushed to GitHub, with 1.0.2, 1.1.0 and the market notes. No tag or release: the download is still 1.0.1 |
| 2026-12-25 | Linux port: route chosen, and a throwaway smoothness test built in a virtual machine on `spike/linux-smoothness`. The reading engine compiles on Linux with two lines changed, and its 142 unit tests pass there. Not tried on a real Linux screen |
| 2026-12-25 | On Kyle's word the Linux version goes straight to a working app instead of waiting on the smoothness test. Design written on `feat/linux`, not approved yet |
| 2026-12-25 | Kyle approved the design. The Linux version was built in full on `feat/linux`: screens in GTK 4, importer, installer, tests on X11 and Wayland. A fresh review found 12 faults, all fixed. The Mac-only code moved into `Mac/`. Not merged or pushed |
| 2026-12-26 | Release notes for 1.1 cover Linux, and the README has Linux download steps, on `feat/linux`. The install command in both was run on the packed file. Nothing merged, pushed or published |
| 2026-12-26 | Looked into a Windows 11 version: what carries over from Linux, and what has to change. Nothing built. `feat/linux` still merges into `main` without conflicts |
| 2026-12-26 | Kyle can test Windows 11 on his desktop after his holiday, and asked for the plan first. Design in six phases written on `feat/windows`. Not approved, nothing built |
| 2026-12-26 | Kyle asked for speed benchmarks of the Linux build: `linux/bench`, results in [PROOF.md](../PROOF.md). The app's code is unchanged, so the file with the tester still stands |
| 2026-12-26 | Kyle on the Windows plan: for anyone, no Windows 10, unsigned is fine, the app first |
| 2026-12-26 | On Kyle's word: the Windows version waits until he's back. Nothing created or pushed for it |
| 2026-12-30 | Asteria rebuilt in Rust and Slint, beside the Swift app and on the same library. Proven on the Mac; on Linux, on hidden screens only |
| 2026-12-30 | On Kyle's word: the rebuild merged into `main` with `feat/linux` and `feat/windows`, which it was built on, and pushed. No tag or release |
| 2026-12-30 | On Kyle's word: the Rust app installed as `Asteria.app`, the Swift one kept as `Asteria 1.1.app`. The installed copy matches the tested build and passes its settings self-test on a throwaway library; his places and settings are unchanged |
