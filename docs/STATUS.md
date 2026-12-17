# Status

Read this first. Evidence is in [PROOF.md](../PROOF.md), reasons in [DECISIONS.md](../DECISIONS.md).

## Now

**v1.2 is done and installed** in `~/Applications`, and on `main`. Every check and stress test passes. What's left is Kyle's week of reading.

## Open

- Kyle's check: used for a week without issues.
- There's no GitHub backup. Waiting on Kyle.
- `kyle-cli book` is on the unmerged branch `feat/speed-reader` in `config-kyle-osx`.

## Timeline

| When | What |
| --- | --- |
| 2026-12-16 | v1: compiler and player (`feat/pilot`) |
| 2026-12-16 | v1.1: minimap and H J K L, accepted by Kyle (`feat/minimap`) |
| 2026-12-16 | v1.2 started (`feat/v1.2`, on top of v1.1) |
| 2026-12-17 | v1.2 built and stress-tested; a whole-branch review found ten faults, all fixed; the library grid redrawn for smooth scrolling |
| 2026-12-17 | Scrolling measured on the new grid: no dropped frames. Everything but the 30-minute read run again, v1.2 installed |
| 2026-12-17 | `main` created from `feat/v1.2`, on Kyle's yes. v1 and v1.1 are in it too |
