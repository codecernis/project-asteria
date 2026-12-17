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

- Old web pages write curly quotes as `&#145;` to `&#148;`, which come out as nothing. Browsers read those numbers as Windows-1252
- The migration code could go once nobody has the old app
