# Asteria 1.1: settings, look and motion

Kyle asked for richer settings, Apple-style animation and a premium feel, then went to sleep with "I'll let you build and merge it". So the choices here are the builder's, for him to veto. They come from four reviews (what readers miss, design, settings, motion), checked against the code and his five books.

## Goal

The word stays the calmest and strongest thing on screen. Everything around it should feel made by one hand: it lines up, answers at once, and moves only when that helps you follow what happened.

**Not building:** accounts, stats, streaks, sounds, AI, custom colours, key rebinding, a tour, two or more words at a time, animation settings (macOS's Reduce Motion decides).
**It has failed if** a word is ever late or moves, a key ever waits for an animation, or Settings turns into a cockpit.

## Approaches

| Way | Trade-off |
| --- | --- |
| **One pass over what's there (picked)** | Keeps the proven clock, grid and tests. Every screen changes a little |
| Rebuild on stock macOS controls and materials | More "Mac" for free, but stock switches were dropped once already (DECISIONS v1.2), and blur behind a reading page competes with the word |
| Motion only | Fast, but animating things that don't line up makes that easier to see |

## Reading

- Pauses at punctuation: short, normal, long. Status windows: shorter, normal, longer, wait for Space. Both are worked out in the player, so no book needs importing again
- Stop at each chapter's end (off), and after 10, 20 or 30 minutes with no key or click (20)
- `b` goes back to where you were reading before a jump or a nod-off, and `b` again returns
- Return pauses anywhere, status windows included. Words after a status window start slowly. A scene break lasts 5 words, not 2
- Picking the chapter you're in only closes the list
- Paused, the footer says where you are in the whole book: `Chapter 412 of 552 · 74.6% · about 31 h left`
- A lone `「` or `–` joins the next word (importer; needs books imported again)

## Look

- Red means your place: anchor, map mark, progress. Errors are peach, the picked cover's ring is the text colour, a card's countdown is teal, scene titles are yellow because red on mauve hid the anchor
- Faint text is at least 4.5:1. One reading column: the paused text starts where the guide lines do
- Covers fill the row to the right margin, with a hairline edge. Settings gets a clear title bar and grouped rows in three tabs: Reading, Appearance, Library
- Four themes: Mocha, Night (true black), Everforest, Paper (light). Three built-in faces: serif, sans, rounded
- Key hints are drawn as keys. Status windows set `Key: value` in two columns

## Motion

| Name | Curve | For |
| --- | --- | --- |
| glide | spring 0.38, no bounce | A cover opening into the book, and back |
| settle | spring 0.30, bounce 0.15 | Things arriving |
| snap | spring 0.22, no bounce | Things following your hand |
| fade | ease-out 0.15 | Opacity, and all of the above under Reduce Motion |

Things may arrive softly but leave at once if they cover the word or hold the keyboard. Stays instant: every word, stepping, chapter changes, text size, the map, the progress line, search.

## Done means

- `scripts/test` and all of `scripts/prove` pass, plus a new `premium` row: the new settings by real clicks, themes, `b`, Return, and animations interrupted by keys
- Timing rows run with motion on and drift stays under 0.02%; no dropped frames in `stressgrid`
- Every screen looked at in every theme, at 640×440 and 960×600
- Old `settings.json` and `progress.json` open unchanged
