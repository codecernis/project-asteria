# Asteria: rebrand and GitHub handover

Kyle's brief of 2026-12-17, kept as he gave it. The calls added while checking it are at the end.

## 1. What and why

The speed reader gets a name: **Asteria**, the Greek Titaness of falling stars. Words fall one by one like shooting stars, and the red anchor letter is the star. It sits beside Kyle's other Greek-named tool, Hermes.

This task does three things:
1. Renames **everything** through a script you can re-run.
2. Moves Kyle's existing data across **without losing a single reading position or setting**.
3. Creates a **private** GitHub repo and pushes.

Opus orchestrates with Sonnet subagents, calls go in `DECISIONS.md`, nothing counts as done without proof, every fix becomes a check, and ideas go in `IDEAS.md`. Keep the whole-branch review at the end.

## 2. Names (decided)

| Thing | Old | New |
|---|---|---|
| App name, window, menus, About | Speed Reader | **Asteria** |
| App bundle | `Speed Reader.app` | `Asteria.app` |
| Bundle ID | `local.kyle.speed-reader` | `local.kyle.asteria` |
| Swift package / target | `SpeedReader` | `Asteria` (`PlayerCore` stays) |
| Rust crate / bundled CLI | `speed-reader-book` | `asteria-book` |
| Library folder | `~/Library/Application Support/SpeedReader/` | `~/Library/Application Support/Asteria/` |
| Repo folder | `~/developer/project/speed-reader` | `~/developer/project/asteria` |
| GitHub | (none) | `codecernis/asteria`, **private** |
| `kyle-cli` command | `kyle-cli book …` | unchanged; just point it at `asteria-book` |

## 3. The refactor script: `scripts/rebrand`

- One script, safe to re-run: a second run changes nothing. `--dry-run` prints every file and line it would change.
- It renames identifiers, strings, file and folder names, `Package.swift`, `Cargo.toml`, the Info.plist, the build script, the README, and the selftest and proof scripts.
- It **does not rewrite history**: no rewriting old commits, and no edits to dated docs in `docs/superpowers/` or the "Earlier versions" part of `PROOF.md`.
- Normal commits on a branch `feat/asteria`, then merge into `main`.

## 4. Data migration (the part that must not fail)

On first launch, Asteria checks for the old data and moves it across:
- The **library folder**, including book packs, covers and progress, **if the user is still on the default location**. If Kyle chose a custom library folder, keep pointing at it and only carry the setting across.
- **Settings and per-book state** saved under the old bundle ID: default speed, per-book speeds, text size, minimap state, watched folder, and library folder.
- Moving is copy → verify → then trash the old copy (Trash, not delete). If verification fails, keep the old data and show a one-line message.
- It runs once. A marker records that it's done.
- **Replace the installed app:** put `Asteria.app` in `~/Applications` and move `Speed Reader.app` to the Trash. This doesn't need Kyle's yes.

## 5. Branding

- **Icon:** redraw with `scripts/icon.swift` as a single **falling star** whose head is the same red as the anchor letter, with a soft trail, on the app's dark background. It should still read at 16 px.
- **README header:** "**Asteria** — one word at a time, like falling stars." Add the icon, a short one-paragraph description, then the existing content.
- **Library title bar:** "Asteria" in the reading serif. Small and quiet, nothing louder.

## 6. GitHub (Kyle said yes)

Before pushing, check:
- `.gitignore` covers `samples/`, any book text or EPUBs, `target/`, `.build/`, `dist/`, `.worktrees/` and `.superpowers/sdd/`.
- Run a secret scan: no tokens, keys, `.env` files or personal paths beyond `~`.

Then `gh repo create codecernis/asteria --private --source . --remote origin`, push `main`, plus `feat/*` branches only if they hold anything not in `main`. Confirm with `gh repo view codecernis/asteria --json visibility,defaultBranchRef`: `PRIVATE`, default branch `main`, and the remote's latest commit matches local `HEAD`.

**Stop and ask Kyle** if the repo name is taken, `gh` isn't signed in, or anything would make the repo public. Never sign in on his behalf.

The `config-kyle-osx` branch `feat/speed-reader` is updated to call `asteria-book`, and renamed to `feat/asteria`. **Don't merge it.**

## 7. Definition of done (`PROOF.md`, "v1.3 — Asteria")

- `scripts/rebrand --dry-run` on a fresh checkout of the old `main` lists every change, and a second real run changes nothing.
- A search for `Speed Reader|speed-reader|SpeedReader|speed_reader` finds nothing outside the migration code, history docs and old commits. Paste the output.
- `scripts/prove` passes in full under the new name.
- Migration test on a copy of Kyle's real data: every book, reading position (to the word), per-book speed and setting identical. A second launch doesn't migrate again. A forced verification failure keeps the old data.
- Custom-library-folder case: setting carried, nothing moved.
- `Asteria.app` installed in `~/Applications`, launching to the library in under 1 s, and the old app in the Trash.
- Icon stills at 16, 32, 128 and 512 px in `proof/`.
- GitHub: `PRIVATE` and `main`, SHAs match, secret scan clean.
- Whole-branch review done, findings in `CHECKS.md`.
- Unticked line for Kyle: "Opened Asteria and my books and places were all there."

## 8. Hand-off

One short message: the repo link, what moved, the calls made, and what Kyle should check first.

## Found while checking the brief

- **Sections 3 and 6 clash.** Old commits held book passages, covers (the film and stills) and home paths. Asked, Kyle said "the safest and most optimal solution". Chosen: those were stripped from history before the first push. The original is in `~/developer/project/asteria-original-history-2026-12-17.bundle`, checked by restoring it. A push can't be taken back; a rewrite with a backup can. The film uses made-up books from now on.
- **All settings are in the library home, not under the bundle ID.** Only window sizes are in the old preferences. Both are carried.
- **A custom library folder holds only book packs.** Places and settings are always in the home, so the home is always carried and the custom folder is never touched.
- **`asteria-book` can create the new home before Asteria first opens.** Migration has to merge with it, not skip or overwrite.
- **If migration fails, an empty library would be a second fault,** since new places would be saved there. Asteria uses the old home until migration works.
