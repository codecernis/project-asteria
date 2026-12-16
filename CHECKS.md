# Checks

Every correction gets a check, so it can't come back.

| Found | Was wrong | Check |
| --- | --- | --- |
| Build, 2026-12-16 | The red letter wandered by up to a pixel, because macOS snaps glyphs to whole pixels | `--selftest anchor` fails beyond 0.1 pt |
| Build, 2026-12-16 | A close neighbour painted over the edge of the red letter ("Awwa") | Same check |
| Build, 2026-12-16 | ORV's contents page was imported as chapter 1 | `navigation_links_and_images_go` |
| Build, 2026-12-16 | An illustration page with a stray "!" became a chapter | `empty_documents_are_skipped` |
| Build, 2026-12-16 | `Princemaker77¹` kept its footnote marker | `superscript_markers_go_but_powers_stay` |
| Build, 2026-12-16 | `Title: 'Bird'` stopped a plain-text status window from being a card | `plain_status_lines_become_a_card` |
| Build, 2026-12-16 | A short line like "Yes." could resume in the wrong chapter | `aShortLineDoesNotMatchInAnotherChapter` |
| Build, 2026-12-16 | The screen could go to sleep mid-chapter | `--selftest keys` |
| Build, 2026-12-16 | Esc left the wrong book selected in the library | `--selftest keys` |
| v1.1, 2026-12-16 | The minimap's mark would leave slivers behind: the repainted area was 1 pt too small | Reviewed with a pixel comparison of 1,633 moves; the repainted area now comes from one function, `dirtyRect` |
| v1.1, 2026-12-16 | Minimap bars spilled above the strip when scrolled | `--selftest minimap` |
| v1.1, 2026-12-16 | A v1 `progress.json` must keep its places in v1.1 | `aVersionOneProgressFileStillLoads` |
| v1.1, 2026-12-16 | The anchor self-test crashed when the saved place was past chapter 5 | It now starts at chapter 1 |
