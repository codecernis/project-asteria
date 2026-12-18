# Status

Read this first. Evidence is in [PROOF.md](../PROOF.md), reasons in [DECISIONS.md](../DECISIONS.md).

## Now

**v1.3 is done: the app is called Asteria.** It's installed in `~/Applications`, on `main`, and on GitHub as the public repo `codecernis/project-asteria`. Kyle's library, places and settings moved across, and every file was checked.

## Open

- **The audit fixes are merged into `main` and installed, but not pushed:** `main` is ahead of GitHub. Pushing is Kyle's call.
- `scripts/prove` and `scripts/stress` haven't been run in full since the audit fixes.
- Kyle: open Asteria and see that the books and places are there. Then a week of reading.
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
