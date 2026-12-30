# The loop

Run once per turn of the loop, until **Stop** says so. The job is in [the handover](docs/superpowers/specs/2026-12-30-rust-handover.md). Progress is in `docs/RUST.md`; create it on the first turn. Trust that file and Git, not your memory of the chat.

## Each turn

1. **Look.** Read `docs/RUST.md`, `git log --oneline -15` and `git status`. Re-read the handover's Limits. If the last turn left something half done, finish or undo it first.
2. **Pick one thing:** the first unticked item of the earliest unfinished part. Small enough to finish and prove this turn. On the first turn of a part, write its short plan in `docs/RUST.md`.
3. **Test first.** Write the check, see it fail, then build until it passes. Compare with the Swift app, not with your idea of it.
4. **Prove it.** Run the check again from a fresh build, then `cargo test`. Look at a picture of anything visual. Never tick an item on a guess.
5. **Record.** Tick it in `docs/RUST.md` with the command and result. Decisions go in `DECISIONS.md`, faults in `CHECKS.md`, ideas in `IDEAS.md`. Commit, with no AI credit line.
6. **Go on.** If anything is left, start the next turn now. Only wait if something is running.

At the end of each part: read the whole part's changes as a stranger would, try to break it, fix what you find, and write three lines in `docs/STATUS.md`.

## When stuck

- The same check fails three times: write down what was tried, park it in `docs/RUST.md` under "Stuck", and take the next item that doesn't need it.
- Never weaken a check, or change the Swift app, to make something pass.
- The screen is locked or asleep, or Low Power Mode is on: leave the timing items and do others.
- A choice the handover doesn't cover: decide, log it, go on. Kyle is away.

## Stop

- **Done:** every item under "Done means" has evidence, checked again from a fresh build on the last turn.
- **The reader can't be made good enough:** after three real attempts, the letter is off by more than 0.1 points, or more words are late than in Swift. Stop building screens, and report the numbers. Asteria then stays in Swift.
- **Only stuck items, or items only Kyle can do, are left.**
- **Going on would break a Limit.**

Then update `docs/STATUS.md`, `PROOF.md` and Kyle's Second Brain, end the loop, and finish with one short message: what works, what doesn't, the calls you made, and what Kyle should try first.
