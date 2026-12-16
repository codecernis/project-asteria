# Status

Read this first. Evidence is in [PROOF.md](../PROOF.md), reasons in [DECISIONS.md](../DECISIONS.md).

## Now

**v1.2 is built, and one check short of done,** on `feat/v1.2`. Everything passed except scrolling 55 covers. The grid was redrawn to fix that, then the Mac locked before it could be measured.

## Next

About 20 minutes, with the Mac unlocked, plugged in and left alone:

1. `SR_ROWS=library scripts/stress`: the scrolling check.
2. `scripts/prove`: everything again on the new grid. Then look at the stills in `proof/demo`.
3. `scripts/build-app --install`. v1.1 is still the installed one.
4. Update the top of `PROOF.md`.

## Open

- Kyle's check: used for a week without issues.
- Nothing is merged to `main`, and there's no GitHub backup. Waiting on Kyle.
- `kyle-cli book` is on the unmerged branch `feat/speed-reader` in `config-kyle-osx`.

## Timeline

| When | What |
| --- | --- |
| 2026-12-16 | v1: compiler and player (`feat/pilot`) |
| 2026-12-16 | v1.1: minimap and H J K L, accepted by Kyle (`feat/minimap`) |
| 2026-12-16 | v1.2 started (`feat/v1.2`, on top of v1.1) |
| 2026-12-17 | v1.2 built and stress-tested; a whole-branch review found ten faults, all fixed; the library grid redrawn for smooth scrolling |
