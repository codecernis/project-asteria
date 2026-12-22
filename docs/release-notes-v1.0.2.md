Asteria 1.0.2: more status windows, fewer lost lines, and repeated words that move.

## New

- A word that looks the same as the last one ("Bang! Bang! Bang!") blinks, so it no longer seems stuck.
- After a pause of more than five seconds, or when you open a book again, **Space** starts the sentence again. It still shows the word you stopped at. A word you picked yourself is where it starts.

## Fixed

- Status windows written as tables, as `<pre>` blocks, or as plain `Name: value` lines now get their own screen. Before, they flashed past one word at a time, and `<pre>` text was thrown away.
- A status window too tall for the screen is split into several.
- Story text in a `<pre>` block is read. Drawings made of characters are still skipped.
- "T.N.T." at the start of a line isn't taken for a translator's note.
- Curly quotes and dashes written the old Windows way (`&#147;`) show up.

Books already in your library keep their old text until you import them again and choose **Replace**. Your place is kept.

## Known issues

- It has been tested on one Mac, running macOS 27.
- A book close to the 200 MB text limit takes about 5 GB of memory to import.
- A line starting `TL:` is always taken for a translator's note, even if a character says it.

MIT licence.
