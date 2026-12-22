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
- Themes from kyle-osx: Catppuccin, Everforest, Rosé Pine
- At a chapter's end, choose between carrying on and stopping on a "Chapter done" card

## Noticed while building v1.2

- `kyle-cli book list` still looks in the default library folder only; it should read `library-folder`
- Open an EPUB with Asteria from Finder or by dropping it on the Dock icon

## Noticed while fixing the audit

- The migration code could go once nobody has the old app

## Reading review, 2026-12-23

Measured on Kyle's five books at 400 wpm. Found by reading the code and the packs, not by watching the screen.

1. **A repeated word looks frozen.** "Bang! Bang! Bang!" draws the same picture three times. 1,476 spells in the five books, 483 of them over a second; the longest is 24 marks, 8.3 s. Blink between them, or show a count
2. **Space after a pause starts mid-sentence.** Over half of all words are five or more words into theirs. Go back to the sentence's start after a pause of more than a few seconds
3. **Nothing shows that someone is speaking** between the first and last word of a line: 12 to 27% of all words. A faint quote mark by the guide lines, perhaps
4. **Long hyphenated words are rushed.** `four-meter-tall` is one word, and each part gets about 0.6 to 0.75 of a plain word's time. Split at the hyphens, or give it more time. About 1,700 in the five books
