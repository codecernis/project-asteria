# Ideas for v2

Not built, on purpose.

- iPhone app, and syncing your place between devices
- Slow down on rare words
- Two or three words at a time
- Split run-together shouting (`TeethTeethTeeth…`) into words
- Show volume names (Lord of Mysteries has them) in the library or chapter title
- A whole-book minimap, search, bookmarks, and a side-by-side text pane (out of scope for v1.1)
- `j` / `k` to move through the library

## Parked for v1.3

- Break reminders
- The Rosé Pine theme

## Noticed while building v1.2

- `kyle-cli book list` still looks in the default library folder only; it should read `library-folder`
- Open an EPUB with Asteria from Finder or by dropping it on the Dock icon

## Noticed while fixing the audit

- The migration code could go once nobody has the old app

## Left from the reviews, 2026-12-23

Seven agents and the reading review; what isn't here was built in 1.0.2 and 1.1. Checked against the code or counted, except where it says so.

**Worth doing next**

1. **New chapters of a book that's still coming out.** Replace says "Added", not how many chapters came, and a finished book still says 100%
2. **"What was happening?"** After a day or more away, open on a still page: when, which chapter, and the last few paragraphs
3. **Nothing shows that someone is speaking** between the first and last word of a line: 12 to 27% of all words. A faint quote mark by the guide lines, perhaps
4. **Long hyphenated words are rushed.** `four-meter-tall` is one word, and each part gets about 0.6 to 0.75 of a plain word's time. About 1,700 in the five books. The player can now fix this without importing again

**Smaller**

5. A chapter card between chapters: "Chapter 412 done, next: 9 min", then on it goes
6. Long numbers get no more time than "the": about 4,600 with four digits or more
7. A cut-off title has no tooltip, and the author isn't shown anywhere in the library
8. VoiceOver can't reach Open With, Reset or Re-import, or tell which cover is picked. Not tested with VoiceOver
9. Click a name in the paused text to see where it came up before, never after
10. A "Match my Mac" theme that follows light and dark
11. Status window time for each book: some are all stats
12. Click the page to play or pause

## Left from the Linux version, 2026-12-25

1. A Flatpak, if a friend's system is too old for the plain download. Kyle would have to write Flathub's files himself
2. Books whose file name isn't valid text can't be imported on Linux; it says to rename them
3. An ARM download. It builds and passes, but nobody has asked
4. Publish the Linux file with the next GitHub release
