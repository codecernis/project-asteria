# Decisions

Calls made by the builder. Kyle can overrule any of them.

## Rust

- **The word is drawn from the fonts macOS already has,** New York, San Francisco and its rounded cut, read from `/System/Library/Fonts` at the weights AppKit calls medium. So a word looks as it does in the Swift app. Nothing is copied into the app. Linux, or a Mac without those files, gets the bundled Literata and Nunito, as the GTK app does.
- **Letters a font lacks come from the font macOS itself would pick** (CoreText is asked), and elsewhere from fontique, which Slint already brings. Emoji can't be drawn from outlines, so in the big word they're a gap; the page and the library show them.
- **skrifa 0.44, not the spike's 0.50.** Slint 1.19 and harfrust 0.12 use 0.44's font reader, so one copy does for all.
- **The word is drawn eight times too wide and averaged down.** tiny-skia puts edges on quarter pixels, which moved the letter up to 0.2 pt on an ordinary screen. Now it's 0.07 at most.
- New packages, all from crates.io and already needed by Slint unless marked: `skrifa` 0.44.0, `tiny-skia` 0.12.0, `fontique` 0.12.0, `memmap2` 0.9.12, `objc2-core-text` and `objc2-core-foundation` 0.3.2, and, new, `harfrust` 0.12.0 for shaping (MIT). Licences are MIT, Apache-2.0, BSD-3 or Zlib.

The rebuild on `feat/rust`, from 2026-12-30. Newest at the top.

| Call | Why |
| --- | --- |
| The red letter in the real window is measured in three steps, with the limit still 0.1 pt: the window shows exactly the pixels drawn, the letter's middle is right when the word is drawn eight times finer, and the screen's pixels don't move its balance point | Read straight off a screen's blurred edges, the middle can be out by up to 0.31 pt with the letter in the right place. The Swift check draws four times finer for the same reason. The rough reading is still printed |
| The system is asked before the app goes, by adding one method to winit's own app delegate | Quit from the Dock, a log-out and a shutdown don't pass through the window. winit has no hook for it |
| `i-slint-backend-winit` 1.19.1 is named in `Cargo.toml` | It's already in Slint. Only there can Slint's default menu bar be turned off, which would replace ours when Settings is in front |
| Questions are sheets drawn in the window, not macOS alerts | One set of screens for the Mac and Linux |
| A greyed menu item says why in its own title | Slint's menus have no tooltips |
| On Linux, Sans is the desktop's own font | The Linux design says so; Literata and Nunito stand in only for Serif and Rounded |
| `openbox` and `at-spi2-core` join the Linux test image, from Ubuntu's own packages | A second window only gets the keyboard from a window manager, and buttons are found through the screen reader's service. Neither goes in the file for friends |
| Two self-test rows differ on Linux: Ctrl leaves a hold alone, and bringing the book in front of Settings isn't tried on Wayland | Only the Mac drops key-ups under ⌘. Wayland lets no program bring its own window forward |
| Each frame still waits for the screen as it's handed over | Tried without, as our clock already keeps time: scrolling 0 late of 7,323 against 1, but at 600 wpm 6 frames were still being handed over when due, against 0. Not worth it |
| The place is saved every 4 seconds while reading, where Swift waits for 5 | Swift can lose a little over 5 seconds to a kill, and the goal is under 5 |
| Titles are cut at 400 letters wherever they're shown | Nothing shows more, and laying out a million letters takes 6 seconds |
| `scripts/crate-licences` writes the crates' licences into the app | Most ask for it, and no tool had to be added. The crate `objc2-core-graphics` 0.3.2 (MIT) was already in the lockfile; the self-tests now use it to post real keys and wheel turns |
| Light words other than the big one are drawn 0.19 pt fatter on each side, and small interface text gets its own spacing and weight | macOS does both for the Swift app. The amounts come from the same words in pictures of both apps. The big word is left as its letter was proven |
| Slint 1.19.1 with its FemtoVG renderer | Slint's own licence is the royalty-free one, which asks for a notice: it's in Settings, Library. The other packages in the tree offer MIT, Apache-2.0, BSD, Zlib, ISC, BSL, Unicode or CC0 |
| `image` 0.25.10 reads covers; `serde` and `serde_json` the settings and places; `unicode-normalization` and `unicode-segmentation` split words as Swift does; `libc`, `block2` and the `objc2` family call macOS | Each does one job the standard library doesn't. All are MIT or Apache-2.0 |
| `crates/core`, `crates/shell`, `crates/app` beside the importer, in one workspace | The handover's shape. `core` knows nothing of Slint or colours, `shell` nothing of books |
| Colours are in `shell`; the theme's *name* is in `core`, because it's in `settings.json` | So `shell` can be lifted out for the other apps |
| Rust tests keep the Swift tests' names, in snake case, and `scripts/test-twins` checks none is missing | A list kept by hand would go stale |
| The two sets of rules are compared by their bits, not to so many decimals | They came out identical, so there's no need for a tolerance |
| Titles are sorted by our own code, and the order macOS gives is written into a test | Swift asks the system, which Linux doesn't have. Two titles in 58 I made up still differ: ones starting with `…` or `Ⅳ` |
| `progress.json` and `settings.json` look slightly different inside (`"a": 1`, not `"a" : 1`) | Both apps read both. Every key and value is the same |
| Crates: `serde` 1.0.230 and `serde_json` 1.0.157 (reading packs and settings), `unicode-segmentation` 1.14.0 (an accent stays with its letter), `unicode-normalization` 0.1.26 (searching "cafe" finds "Café"), `libc` 0.2.192 (is this folder writable, what's the local time). All MIT or Apache-2.0 | Only `unicode-normalization` had to be downloaded, about 125 KB. Writing a JSON reader or Unicode tables by hand would be more code to get wrong |

| Call | Why |
| --- | --- |
| No Xcode | The Command Line Tools build and test this app. Only SwiftUI's `@State` macro needs Xcode, so the code uses `@Observable` instead |
| No Rust crates | macOS ships `unzip`, and these books' XHTML is simple. Nothing to download or keep updated |
| Own repo at `~/developer/project/asteria`; `kyle-cli book` is a thin wrapper | The config repo's runtime code is Python stdlib only, and it's live. A Rust and Swift app doesn't belong in it |
| A pack is a folder with one JSON file per chapter | Lord of Mysteries is 2.7M words. The player loads one chapter at a time, so opening is instant |
| `message` means `「…」` and `【…】` paragraphs | The spec named the tag without defining it. The ORV books use these thousands of times, for story text and special voices |
| Cards are `<fieldset>`, `div.box`, or a `[Title]` line followed by 2+ `Key: value` lines | That's how the real books mark status windows |
| A line counts as boilerplate if it repeats at the top or bottom of 25%+ of chapters | Catches "Read Comments", "Discord" and the translator's name without a hard-coded list. Sound effects mid-chapter are safe |
| `…` splits glued words too, not just dashes | `Well…I` is as hard to flash as `Well—I`, and these books are full of it |
| Closing author's notes are cut | They sit at the end of chapters and break the story. Every long cut was checked by hand: no story text is lost |
| Book packs keep no pictures, and figure captions are dropped | A word flasher can't show them. **Changed in v1.2:** the cover is the one picture a pack keeps |
| Card time is `60 / wpm × (6 + words)`, kept between 10 and 100 words | 2 to 20 seconds at 300 wpm, and it follows your speed |
| Ramp-up starts 60% slower and eases to full speed over 2 seconds | Cards skip the ramp |
| After a stall or sleep, reading carries on with the next word | Racing to catch up would skip text |
| The anchor is centred on the letter's ink | Lining up its left edge would make "i" and "W" look off-centre |
| ← within the first three words of a sentence goes to the one before | Otherwise pressing it twice would never get further back |
| New York, Apple's serif, until Literata is downloaded | Your rule is to ask before any download. The app uses `player/Fonts/Literata-Medium.ttf` if it's there |
| `samples/` isn't committed | It's the books' text, which shouldn't end up on GitHub |
| The demo is filmed by the app drawing its own window | The shell has no screen recording permission, and this needs none |
| The screen stays awake while words are playing | Reading needs no key presses, so the Mac would dim it mid-chapter |
| A run-together word too long for the window runs off the right edge | Pausing shows it in full. Shrinking it to fit would make it unreadable |

## v1.1

| Call | Why |
| --- | --- |
| The strip is 110 pt wide and starts 28 pt below the top | macOS's title bar swallows clicks in that top strip |
| One bar per word, one point per letter | Reads like Zed's map, and every word is big enough to click |
| Scene titles are mauve on the map, system messages and status windows teal, `「…」` and `【…】` lines lavender | The same colours the words have |
| The map scrolls only when the mark nears the top or bottom edge, and never while the mouse button is down | Otherwise it would slide out from under a click or drag |
| During blank pauses the mark stays on the last word | It would blink off at every scene break |
| On a status window the mark covers its first line only | Marking every line made one solid red block |
| `j` / `k` skip the blank pauses between scenes | One press is always one visible step |
| A held `j` / `k` saves your place when you let go | Saving on each repeat would write the file 30 times a second |
| The map setting is an optional field in `progress.json` | Files from v1 still open with every place kept |

## v1.2

| Call | Why |
| --- | --- |
| Covers are made with macOS's `sips` | Two of Kyle's five books have WebP covers. `sips` reads them, so there's still nothing to download |
| A guessed cover (the first picture in the text) must be at least 150 px on both sides | Otherwise a scene divider could become the cover |
| v1 and v1.1 books get their cover when they're imported again, not through a "Fetch covers" button | They never saved where their EPUB is, so a button would have to ask for each file anyway |
| Replace or Cancel is asked in a row in the library, not a pop-up | A watched folder can find a duplicate while you're reading. A pop-up would pause the book |
| Books import one at a time, at low priority | Reading timing comes first, and each takes 1 to 3 seconds |
| A deleted book's reading place is kept | Putting it back from the Trash, or importing it again, carries on where you were |
| Re-import asks for the file when the original isn't known or has moved | It's the only way to give older books a cover and an Open With menu |
| Space halves the speed the moment it goes down, not after 250 ms | It can't know yet if it's a tap. Slowing at once means a hold has no jump in it, and a tap stops sooner |
| Holding the Space press that started playback does nothing extra | The brief gives the hold to "while playing", and starting slow would feel like lag |
| A half-speed hold that runs into a status window runs its countdown at half speed | Holding the card open would need a key press you never made |
| `]` past a chapter's last sentence goes into the next chapter | `[` already goes back into the one before |
| A book opened in v1.1 keeps the v1.1 speed until you change it | It had one speed for everything |
| The library folder's path is in a one-line text file, `library-folder` | The app and `kyle-cli book import` both read it, so they can't disagree |
| If the chosen library folder is missing, nothing is created in its place | It may be on a drive that isn't plugged in |
| In the chapter list, a number finds titles that say it before rows with that number | ORV's side story starts at chapter 553, and a prologue shifts every row by one |
| Files already in a folder when you start watching it are left alone | Watching `~/Downloads` would otherwise ask about all five books at once |
| The film captures the app's own windows with an old macOS call that Swift hides | Menus and sheets are separate windows. An app may film its own without screen recording permission |
| Re-import in the right-click menu replaces without asking | Choosing it is the answer. Your place is kept |
| Delete and Reset sheets don't take Return as yes | One stray key shouldn't throw a book away |
| A book imported while you read another one appears in the library when you go back | Listing the library mid-read could hold up a word |
| Opening a second copy on the same library brings the first to the front | Each copy saves the whole places file, so two would undo each other |
| Changing the library folder restarts unfinished imports in the new one | The other choice was refusing the change until they end |
| Watched files are only ticked off once they're added, refused or failed | So quitting halfway loses nothing |
| The settings switches are drawn by the app | The standard ones don't follow the theme, and they hung when accessibility (which VoiceOver and the tests use) read them |
| The proof script asks System Events to bring its own test window forward | macOS won't let an app started from a script take the front, and the focus tests need it. `ASTERIA_NO_NUDGE=1` turns it off |
| The film is a minute long, not 45 seconds | The import, menu and settings need time to be seen |
| The film's import cuts from two books to five | Your reading places in it are made up, and the other three would be 10 more seconds of bars |
| The library builds every cover when it opens, not as you scroll | Building a row mid-scroll dropped frames. It costs about 1 ms a book, so it only matters with hundreds |
| The scrolling test fails on frames the app missed, and only reports the ones it didn't cause | The Mac misses a frame now and then by itself. The test shows what the app was doing in each gap, and measures with nothing scrolling too |

## v1.3, Asteria

| Call | Why |
| --- | --- |
| The old commits lost the film, its stills, three home paths and one book quote before the first push | Kyle's brief said both "no book text or home paths on GitHub" and "no rewriting old commits". Asked, he said "the safest and most optimal solution". A push can't be taken back; a rewrite with a backup can. The untouched original is `~/developer/project/asteria-original-history-2026-12-17.bundle` (`git clone` opens it) |
| The repo is `project-asteria`, but the app, the command and the folder stay `asteria` | It matches Kyle's other GitHub repos. Renaming the app again would mean moving the library again |
| MIT licence | Kyle's choice, and the same as Project Argus |
| The film uses five made-up books | The same reason, from now on. `scripts/make-books` writes them |
| `scripts/scan` checks every commit before a push | A one-off look can't be repeated. It finds 45 problems in the original history and none in this one |
| Places and settings always move, even with a custom library folder | That folder holds only book packs. Everything else is in the app's own folder, so "move nothing" would have lost every place |
| If the move fails, Asteria uses the old folder that time | An empty library would look like a loss, and new places saved in it would block the next try |
| If the old app is open, Asteria moves nothing and quits | The old app keeps places in memory, so one could be saved after the copy |
| Books imported by `kyle-cli` before Asteria first opens are kept, and win over an older copy | They're newer |
| The old window sizes move too, and the old preferences file goes to the Trash | They're the only things kept under the old bundle ID. The settings were never there |
| Every file is compared byte for byte, so the first launch takes about 2 seconds | It happens once |
| The code that knows the old name is in files called `Migration…`, which `scripts/rebrand` skips | Otherwise running it again would rewrite the very names the move looks for |
| `proof/` isn't renamed by the script | It's evidence. Running the tests again rewrites it |
| The Rust package and library are `asteria`; only the command is `asteria-book` | It matches how they were named before |
| Version 1.3.0 | The brief calls it v1.3 |

## The audit, 2026-12-17

| Call | Why |
| --- | --- |
| A places or settings file that can't be read or copied is locked until Asteria is opened again | What the app holds is empty by then, so any save would wipe the real file, even if the file has become readable since |
| Damaged files are kept under dated names, and the same damage only once | One fixed name meant a second failure replaced the first copy |
| A damaged places file gives back the entries that still make sense. Damaged settings go back to the defaults | Places can't be made again; settings take a minute |
| A chapter whose words and paragraphs don't add up is refused | The player would crash on it. All 4,173 chapters in Kyle's library pass |
| An EPUB with an empty chapter file is refused, but `unzip`'s warnings alone are not | Many files that only warn import correctly. The empty file is the sign that a chapter was lost |
| At most 200 MB of text in a book | It takes about 25 times that in memory while importing. Kyle's longest book has 19 MB |
| Any link inside an EPUB means it's refused | macOS 27's `unzip` refuses links that lead outside, but Asteria runs on macOS 15 too, which wasn't tested. Books have no use for them |
| An `<a>` with no address isn't a link | It only marks a place, and whole paragraphs wrapped in one were dropped as navigation |
| UTF-8 and UTF-16 only | They're the two EPUB allows |
| **Turned down:** changes to the migration | Kyle's library has moved and nobody else had the old app. The new copy winning was already decided, and the old one goes to the Trash |
| **Turned down:** the two Rust panics | They can't happen: a chapter always starts with its title and ends with a pause. 2 million random pages and as many random books found none |
| **Turned down:** new book IDs | They would cut every saved place loose. The chance of a clash among 100 books with no English letters or digits in their titles is 0.03% |
| **Turned down:** leaving out `source_path`, and the temp folder check | Re-import, Delete and Open With need the path. The temp folder belongs to one user |

## The attack audit, 2026-12-18

| Call | Why |
| --- | --- |
| Paths are checked against the unpack root itself, not just `/` | An OPF in `OEBPS/` may point to `../Text/c1.xhtml`. That's legal, so `..` stays allowed while it stays inside |
| Covers are streamed out of the zip with `unzip -p` and cut off at 20 MB | The size in the zip's listing can lie. Reading the stream ourselves means nothing past the limit is ever written |
| Covers over 40 million pixels are skipped, and the book still imports | `sips -g` reads only the header. A missing cover is better than a 3.6 GB spike |
| `read at `, `read latest` and `read more at` only count as an advert with a web address in the line | That's what the rule was for. Plain English never trips it |
| Boilerplate is only removed among a chapter's first and last 5 lines | The same windows it was counted in. The middle is story |
| Heading text is never thrown away as a link | Headings aren't navigation |
| A place's chapter and paragraph are clamped to the book before any arithmetic | They come from a file that can be edited by hand. Clamping keeps the nearest real place |
| A chapter's first paragraph must start at word 0 | Otherwise the words before it have no paragraph |
| Quit and window close ask "Keep Importing" / "Quit" only for books added by hand | Watched-folder files come back on the next launch, so they need no warning |
| `PROOF.md` was corrected, not re-proved | `scripts/prove` and `scripts/stress` take about an hour and need the screen. Re-running them is Kyle's check |
| Four streams built in parallel worktrees, merged in turn | Their files didn't overlap. Each fix was re-tested alone by putting its old line back |
| The plan's commit was rewritten on the local branch to drop a home path | `scripts/scan` flagged it. Nothing had been pushed |
| **Not this round:** NaN `chapterFraction`, the re-import gap, double-queued watch files, `scripts/scan`'s narrow rules, `build-app`'s swap | The audit's "small" list. Kyle asked for the eight |
| `www.` counts as an address only where it starts a word | "Awww." and "Ewwww." are dialogue. Found by the verifier |

## The v1.0 release, 2026-12-18

| Call | Why |
| --- | --- |
| The first public release is 1.0.0, not 1.3.0 | Kyle asked for v1.0. v1 to v1.3 were private milestones that mean nothing to anyone reading GitHub. The app and the Rust package now both say 1.0.0; nothing in the code reads the version |
| Source only: no `.app` attached to the release | An unsigned app is blocked by Gatekeeper on other Macs, and signing and notarising needs a paid developer account. The README already says to build it yourself |
| The second audit's three small faults ship as known issues, not fixed | They're old, low risk and recoverable. A late change to import would make the release's evidence weaker. Listed in the release notes |
| The "book from before v1.2" line came out of the README | Only Kyle ever had such a book, and he re-imported all five |
| Nothing pushed, tagged or published | Kyle's rule. The branch, the tag and the release are his to do; the commands are in `docs/release-notes-v1.0.md` |

## v1.0.1, 2026-12-21

| Call | Why |
| --- | --- |
| The release gets a zip after all, signed ad hoc and not notarised | Reverses the 1.0.0 call. Market research put "no download" as the biggest weakness. Notarising costs $99 a year; wait for signs that people want the app |
| The steps say **Open Anyway** in System Settings, not right-click → Open | macOS 15 took the right-click way out, and 15 is the oldest version Asteria runs on. The market research has the old advice |
| Apple silicon only | The build makes arm64 only. An Intel build needs another Rust target downloaded and a Mac to test it on |
| `build-app` strips debug entries and remaps Rust's source paths; `--zip` refuses if the home folder is still named | Both programs named `/Users/…` inside. Fine on one Mac, not in a public download |
| Unpacking is measured every 10 ms and stopped past the limit | `unzip` has no limit of its own. One process per chapter, as covers do it, would be slow on 1,400 chapters. It can overshoot by what's written between two looks |
| The version comes from `Cargo.toml` | It was typed in two places |
| An attribute touching the one before it doesn't end the tag, but its value still isn't read | The fault was tag text in the book. `attr` still wants a space before a name, so a `class="box"` stuck to another attribute isn't seen as a card |

## v1.0.2, 2026-12-23

| Call | Why |
| --- | --- |
| A table is a status window if it has two or more lines, at most 200 words, no `h1` or `h2`, and no table inside it | Books also use tables for layout: Infinite Regressor has one around every chapter number |
| Windows guessed from a table or `<pre>` still lose adverts and repeated lines; a `<fieldset>` or `class="box"` doesn't | The book marked those up as boxes. A table can be a site's banner |
| Plain `Key: value` lines need three in a row, short values, no numbers in the names and at least one value that starts with a number | Looser rules made cards of a chat, meeting notes and a timeline in Kyle's books |
| A `<pre>` is a drawing if less than half its letters are in words of three or more | Infinite Regressor has five drawings of rain that shouldn't be read out |
| `TL: …` still goes, even in dialogue | Nothing tells a translator's note from a character called TL, and in webnovels it's nearly always the note |
| The speed setting is left alone | It's a choice about what the number means, not a cleaner fault. Under Open in STATUS |
| A card holds at most 20 lines; a taller one becomes several | 48 lines ran off the window even at the smallest text. 20 fit in the smallest window |

## How reading feels, 2026-12-23

| Call | Why |
| --- | --- |
| The blink is 50 ms at the start of the repeat, and a third of its time at most | Long enough to see at 60 Hz, and the word is still up for most of its time. Timing doesn't change |
| A break is five seconds | Shorter ones are for a thought or a speed change, and the sentence is still in mind |
| No going back after `j`, `k`, `[`, `]`, a click or a chapter jump | You picked that word |
| The page still shows the exact word you stopped at; only playing goes back | The saved place stays exact |
| Not a setting | One behaviour, no switch. If it gets in the way, change the number |

## v1.1: settings, look and motion, 2026-12-23

Kyle was asleep and had said to build and merge it, so these are the builder's calls, for him to veto. The why behind the whole is in [the design](docs/superpowers/specs/2026-12-23-premium-design.md).

| Call | Why |
| --- | --- |
| Pauses and status windows are timed in the player, over what the importer wrote | They apply at once, to books already in the library. The importer's rule can be undone exactly: 5 words in 8.3 million don't fit it, all glitch text |
| Stopping after a nod-off is on, at 20 minutes; stopping at every chapter is off | The first only matters when nobody's there. The second would interrupt people who are |
| It stops at a chapter's end, not mid-chapter | Someone who's awake but still would lose a word for nothing |
| `b` goes to the last place you *read*, not the last place you were | Three quick jumps in a row are one mistake |
| Red means your place, and nothing else | It meant seven things |
| Scene titles are yellow, not mauve (changes a v1.1 minimap call; both changed together) | Red on mauve hid the anchor letter: 1.14 to 1 |
| The picked cover's ring is a view of its own | In each cover, one arrow key made all of them redraw |
| Four themes and three built-in typefaces | Rosé Pine is another dark purple beside Mocha. Dyslexia typefaces would be a download |
| The opening cover is one picture moved by Core Animation, taken off by any key | It can't hold up a word, and nothing covers the word once a key is pressed |
| Chapter changes, text size, stepping and the minimap don't move | They repeat, or happen while words are playing |
| No sounds. One tap on the trackpad, when a drag on the map reaches the chapter's edge | Anything more is noise in a reading app |
| Self-tests run with the animations on | Off, they'd test a different app |
| The timing check turns the slow start off once it's at speed | A slow start now follows every status window, and the formula has none |
| Merged with the 30-minute read unfinished, at about 24 good minutes | Kyle's call: he closed the Mac during it and was about to fly |
| No setting for the blink, the slow start's length, the minimap's side, or animations | Nobody can judge the first two by a number, the third earns nothing, and macOS has the fourth |
| Key hints are one plain row; a narrow window drops the least needed keys | Kyle's call on the look. Which keys go first is the builder's: `j k`, size, Return, then sentences |

## Linux port: the route, 2026-12-25

| Call | Why |
| --- | --- |
| **Kyle:** a Linux version, for a few friends who want to try it, carrying over as much as possible the easiest way | It goes against the market notes' "not worth it now", but these are real testers |
| Share the Swift below the screens; rebuild only the screens in GTK 4 | By line count about two thirds of the app carries over. Rewriting it all in Rust would mean two reading engines to keep in step |
| GTK is called straight from Swift, with no framework between | The word drawing needs GTK's own calls anyway. QuillUI and SwiftCrossUI call themselves unfinished, and SwiftOpenUI's author says it's suspended |
| A smoothness test comes before the design | It's the one thing that could sink this route |
| **Kyle:** the friends get a working app, not just a test | The smoothness test had already answered what a virtual machine can. The first real download answers the rest |
| A plain download with an installer, not a Flatpak | It's shown to run, and a Flatpak would ask each friend for a 435 MB runtime |
| Flathub is left for later | It refuses AI-made packaging files and submissions, so Kyle would have to write those himself |

## Linux port: the build, 2026-12-25

| Call | Why |
| --- | --- |
| Every Mac-only file is in `Mac/`, every Linux one in `Linux/`, and `Package.swift` leaves out the other | No `#if` through the shared files. The app's behaviour is written once |
| One person built it all, no subagents until the review | The pieces lean on each other: every screen needed the same handful of GTK helpers |
| The importer is one static file with no system libraries | It runs on any distribution, whatever its age |
| Covers are shrunk by `asteria --cover`, a process of its own with limits on size and time | The Mac uses `sips` for this. A hostile picture can only bring down that process |
| WebP covers use the system's `libwebp`, opened only when one turns up | Two of Kyle's five books have WebP covers, and GTK often can't read them. Without the library those books get a drawn cover |
| The red letter is centred on its outline as drawn in that word | Pango's own boxes put it up to 0.16 px off, by letter pair and by curve |
| X11 and Wayland both use GTK's own title bar | GTK draws it on both, so the app looks the same |
| The installer checks that the app starts before copying anything, and only removes files it put there | A friend whose system is too old gets a sentence, not a broken menu entry |
| Wayland is tested by running a Wayland desktop inside the hidden X screen | The same real key presses and clicks then test both, and nothing shows on Kyle's Mac |
| The menu entry finds the home folder when it's launched | GNOME's own launcher can't handle a `%` in a program's path, however it's escaped |
| The spike is deleted | The real app does all it did. It's in the history before this |
