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

Measured on Kyle's five books at 400 wpm. Built on `feat/reading-feel`: repeated words blink, and a break starts the sentence again. Not built:

1. **Nothing shows that someone is speaking** between the first and last word of a line: 12 to 27% of all words. A faint quote mark by the guide lines, perhaps
2. **Long hyphenated words are rushed.** `four-meter-tall` is one word, and each part gets about 0.6 to 0.75 of a plain word's time. About 1,700 in the five books

## Quality-of-life review, 2026-12-23

Three agents: the reading screen, the rest of the app, and the text of the five books. Each find below was checked against the code or counted again, except where it says so. None is built. All are small (S) unless marked.

**Worth doing first**

1. **A lone `「`, `–` or `-` flashes up as a word** at the start of a line: 3,738 times, nearly all in ORV main (355 of 552 chapters) and Infinite Regressor (138 of 487). `tokenize` joins a stray mark to the word before, and a line's first mark has none; join it to the next. In ORV main 1,484 closing marks also hang on with a space, which may cost the pause of the full stop before them (the agent found 13 that do). Books need importing again (`src/token.rs`)
2. **Nod off and it reads on to the end of the book,** saving the new place every 5 seconds and keeping the Mac awake. Pause at a chapter's end after about 20 minutes with no key, and when the screen sleeps. Whether it carries on after a sleep wasn't tested (`Reader.tick`, `keepAwake`)
3. **A stray `h` or `l`, or a wrong pick in the chapter list, loses your exact place.** `t` then Return also restarts the chapter you're in. Keep one "where I was" and a key to go back to it; picking the chapter you're in should only close the list
4. **After a status window the words come back at full speed,** with your eyes still on the card. Start slowly again, as after a pause (`Reader.tick`, `spaceUp`)
5. **You can't pause on a status window.** Space skips it, and left alone it moves on. Return is free in the reader and could pause anywhere

**Small and safe**

6. The red message at the bottom of the window can't be closed. Click to close it (`RootView`)
7. The mouse pointer stays on the page while reading. Hide it until it moves
8. A scene break is a 0.3 s blank, about 4,500 in the five books. Make it longer; the right length needs trying (`BREAK_WEIGHT`)
9. No Edit menu, so paste and select-all most likely do nothing in the chapter search (not tried)
10. ⌘⌫ in the chapter search most likely asks to delete the book (not tried). It should be off while the list is open
11. Faint grey text ("New", "Waiting", "No folder chosen") has a contrast of 3.4 to 3.6, under the usual 4.5. Use the lighter grey
12. A cut-off title or import error has no tooltip with the rest, and the author isn't shown anywhere in the library

**Maybe**

13. Long numbers get no more time than "the": about 4,600 with four digits or more. Count a digit as two letters
14. VoiceOver can't reach Open With, Reset or Re-import, or tell which cover is picked. Not tested with VoiceOver
