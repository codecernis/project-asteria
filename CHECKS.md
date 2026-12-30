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
| v1.2, 2026-12-16 | Searching chapters for `12` didn't put chapter 12 first (my spec was wrong) | `--selftest chapters` and `ChapterFilterTests` |
| v1.2, 2026-12-16 | `t` in an empty search box closed the chapter list, so "The…" couldn't be typed (my spec was wrong) | `--selftest chapters` |
| v1.2, 2026-12-16 | In a small window, the paused text lost its current paragraph | `Peek` tries shorter versions; `--selftest readlook` |
| v1.2, 2026-12-16 | `scripts/build-app` kept yesterday's app when the build failed | It stops with "build failed" |
| v1.2, 2026-12-16 | A chosen library folder that was missing got created again, empty | `a_missing_library_folder_is_not_recreated` |
| v1.2, 2026-12-17 | Scrolling 55 covers dropped frames: every cell had its own click view and layout pass | `--selftest stressgrid`: 12 trips, none dropped |
| v1.2, 2026-12-17 | A chapter that couldn't be read said nothing | `--selftest stressfolder` |
| v1.2, 2026-12-17 | The test film recorder crashed on a window with no size yet (the builder didn't report it) | It refuses; `--selftest settings --phase reopen` |
| v1.2, 2026-12-17 | `reimport` self-test ran off the main thread and crashed | `scripts/prove` runs it |
| v1.2, 2026-12-17 | Quitting during a watched-folder import lost those files for good | `--selftest watch --phase arm`, then `pick` |
| v1.2, 2026-12-17 | `Book [1].epub` could import `Book 1.epub` from beside it, because `unzip` reads brackets as a pattern (since v1) | `a_name_with_brackets_opens_that_file_not_its_neighbour` |
| v1.2, 2026-12-17 | Replacing the open book with a later edition left the old chapter on the minimap and in the zoom | `--selftest safety` |
| v1.2, 2026-12-17 | Two running copies overwrote each other's reading places | `--selftest safety` |
| v1.2, 2026-12-17 | Changing the library folder mid-import put books in the old one, with a row saying "Added" | `--selftest safety` |
| v1.2, 2026-12-17 | Reset Chapter went to the wrong chapter after Replace added a prologue | `--selftest safety` |
| v1.2, 2026-12-17 | With the library folder missing, an import said it "stopped unexpectedly" | `a_missing_library_folder_is_said_in_porcelain`, `--selftest safety` |
| v1.2, 2026-12-17 | A book folder copied in Finder showed as a second book, and deleting it deleted the first | `aPackCopiedInFinderIsNotASecondBook` |
| v1.2, 2026-12-17 | On the first book opened, the guide line ran through the text under the word. Seen in a still, missed by every test | `--selftest safety` measures the gap |
| v1.3, 2026-12-17 | Running `scripts/rebrand` again rewrote the old folder name and bundle ID the migration looks for, so it would have found nothing to move | `scripts/test` fails if `rebrand` would change anything |
| v1.3, 2026-12-17 | Kyle's real library had no lock file, so nothing stopped two copies, or the old app, from saving during the move. The tests made the file themselves and hid it | `twoRunsAtOnceNeverLoseOrFail`, `aHomeWithNoLockFileIsLockedAnyway`; the "no lock file" part of `scripts/prove-migration` |
| v1.3, 2026-12-17 | When the move failed and the old library stayed in use, imports went to the new one and didn't appear | The "forced failure" part imports a book |
| v1.3, 2026-12-17 | With a custom library folder, books imported before the first launch ended up where the app doesn't look | `packsInTheNewHomeReachTheChosenFolder` |
| v1.3, 2026-12-17 | A self-test started without a folder of its own would have moved the real library | It refuses to start; `aTestLaunchWithoutAHomeOfItsOwnIsRefused` |
| v1.3, 2026-12-17 | One failed move could block every later one, if a locked file was left in the half-made copy | `aFailedMoveWithLockedThingsInTheCopyDoesntBlockTheNext` |
| v1.3, 2026-12-17 | Linked folders: a linked library never moved, and a linked `books` could end up empty or lose a pack | `anOldHomeThatIsALinkIsFollowed`, `aBooksFolderLinked…` (three tests) |
| v1.3, 2026-12-17 | A watched folder inside the old library still pointed at the old place | `aWatchedFolderInsideTheOldHomeFollowsIt` |
| v1.3, 2026-12-17 | `scripts/prove-migration` would have opened Kyle's real books folder once he chose a custom one, and could pass with no books compared | It copies that folder too, and fails on zero books |
| v1.3, 2026-12-17 | `scripts/scan` missed files renamed and edited in one commit, commit messages, author addresses, tags and binary files | `scripts/test-scan` plants one of each |
| v1.3, 2026-12-17 | A stray byte could cut a proof log short and still say pass | `prove` and `stress` read logs as plain bytes |
| v1.3, 2026-12-17 | `rebrand` overwrote a file when two names became the same | `scripts/test-rebrand` |
| v1.3, 2026-12-17 | `build-app --install` deleted the installed app before copying the new one, even while it was open | It copies first, then swaps, and refuses if Asteria is open |
| v1.3, 2026-12-17 | The random-key test called a saved place wrong when it was on the silent pause that ends a chapter. Reopening there lands on the last word, which is right; all 56,177 words of a test book came back to themselves. The test was too strict, not the app | `everyPlaceComesBackToItsWord`; `--selftest stressspam` |
| v1.3, 2026-12-17 | A stress row ran with the screen locked, so no words were drawn and it looked like a timing fault | `prove` and `stress` wake the screen, and refuse to start if it's locked |
| Audit, 2026-12-17 | A places or settings file that couldn't be read was replaced by an empty one at the next save, with no copy | `aFileThatCantBeReadIsNeverReplaced`, `aDamagedFileThatCantBeCopiedIsNeverReplaced`; `--selftest damage` |
| Audit, 2026-12-17 | A second damaged file replaced the copy of the first | `aSecondDamagedFileDoesntReplaceTheFirstCopy` |
| Audit, 2026-12-17 | One bad entry in `progress.json` lost every place | `oneDamagedPlaceDoesntTakeTheOthers` |
| Audit, 2026-12-17 | A pack with paragraphs out of order, or a word in a paragraph that isn't there, crashed the player | `aChapterThatDoesntAddUpIsRefused` |
| Audit, 2026-12-17 | A damaged EPUB could import with a chapter missing and say nothing | `a_chapter_that_unpacks_to_nothing_is_damage` |
| Audit, 2026-12-17 | A 1.2 MB EPUB could take 10 GB of memory | `a_book_with_too_much_text_is_refused` |
| Audit, 2026-12-17 | An unclosed link or quote dropped the rest of the chapter | `an_unclosed_link_ends_with_its_paragraph`, `an_unclosed_quote_ends_with_its_tag` |
| Audit, 2026-12-17 | A page full of `&` or `¹` took minutes | `a_run_of_ampersands_is_quick`, `a_long_run_of_superscripts_is_quick` |
| Audit, 2026-12-17 | `&eacute;` and most other named characters stayed as code | `every_html_entity_is_known` |
| Audit, 2026-12-17 | UTF-16 pages came out as garbage, and a UTF-16 copy-protection file was ignored | `utf16_files_are_read`, `a_utf16_lock_is_still_a_lock` |
| Audit, 2026-12-17 | A book title could send control codes to the terminal | `control_characters_never_reach_the_terminal` |
| Audit, 2026-12-17 | Failures didn't say why | `failures_say_why` |
| Attack audit, 2026-12-18 | A chapter path of `../` could climb out of the book and copy any readable file into it | `a_chapter_path_cannot_leave_the_book`, and the `inside` asserts in `hrefs_are_decoded_and_resolved` |
| Attack audit, 2026-12-18 | A 4 GB fake cover was written to the temp folder, and a 30000×30000 one took 3.6 GB to decode | `a_huge_cover_file_is_skipped`, `a_cover_with_too_many_pixels_is_skipped` |
| Attack audit, 2026-12-18 | "She bought bread at the market." was cut as an advert | `ordinary_sentences_are_not_adverts` |
| Attack audit, 2026-12-18 | A short line repeated at chapter edges ("No.") was cut from the middle of chapters too | `boilerplate_in_the_middle_is_story` |
| Attack audit, 2026-12-18 | A heading that was a link was dropped, leaving "Untitled" | `a_heading_that_is_a_link_is_kept` |
| Attack audit, 2026-12-18 | A hand-edited place with a huge or negative chapter or paragraph number crashed the app | `AbsurdPlaceTests` |
| Attack audit, 2026-12-18 | A chapter whose first paragraph started after word 0 passed the damage check, then crashed | `aChapterWhoseFirstParagraphStartsLateIsRefused` |
| Attack audit, 2026-12-18 | Quitting or closing the window threw away books still importing that Kyle had added by hand | `QuitCheckTests`; the alert itself is checked by eye (PROOF.md) |
| Attack audit, 2026-12-18 | The fix plan quoted a full home-folder path; `scripts/scan` caught it before any push and the local history was rewritten | `scripts/scan` (already in place) |
| Attack audit, 2026-12-18 | "Awww." and "Ewwww." were cut as web addresses, because `www.` counted anywhere in a word | `awww_is_not_an_address` |
| Attack audit, 2026-12-18 | A test-revert check put a file back with an old timestamp, so cargo ran a stale build and a test looked broken | Touch files after restoring them, and trust a fresh build only |
| Second audit, fixed 2026-12-21 | `title="5 > 3"class="x"` put tag text into the book | `attributes_that_touch_are_still_attributes` |
| Second audit, fixed 2026-12-21 | An EPUB that lied about its size was unpacked in full before it was refused | `a_book_that_lies_about_its_size_is_stopped_early` |
| Second audit, fixed 2026-12-21 | With places and settings both damaged, only the places warning showed | `--selftest damage --phase both`, in `scripts/prove` |
| v1.0.1, 2026-12-21 | The built app named the home folder: Rust's panic paths and the debug entries. `strings` missed the second | `scripts/build-app --zip` greps the raw bytes and refuses |
| v1.0.2, 2026-12-23 | A status window in a table flashed past word by word | `a_table_of_stats_is_a_card`, `a_table_used_for_layout_is_not_a_card`, `adverts_and_links_in_a_table_still_go` |
| v1.0.2, 2026-12-23 | Everything in a `<pre>` was thrown away | `preformatted_stats_are_a_card`, `preformatted_story_is_read_and_drawings_are_not` |
| v1.0.2, 2026-12-23 | Stats under a plain "Status" weren't a card | `stats_under_a_plain_heading_are_a_card` |
| v1.0.2, 2026-12-23 | The first fix for that made cards of a chat, meeting notes and a timeline | `a_chat_or_a_list_of_two_is_not_a_card` |
| v1.0.2, 2026-12-23 | The first fix also took minutes on a very long chat | `a_very_long_chat_is_quick` |
| v1.0.2, 2026-12-23 | "T.N.T." was dropped as a translator's note | `tnt_is_not_a_translators_note` |
| v1.0.2, 2026-12-23 | `&#147;` and its neighbours came out as nothing | `old_windows_character_numbers_are_understood` |
| v1.0.2, 2026-12-23 | A card of more than about 40 lines ran off the top and bottom of the window | `a_window_too_tall_for_the_screen_is_split` |
| Reading review, 2026-12-23 | A repeated word looked frozen, for up to 8 seconds | `--selftest blink` looks at the pixels; `aRepeatedWordBlinks`, `aBlinkNeverTakesMostOfAWord` |
| Reading review, 2026-12-23 | Reading again after a break started in the middle of a sentence | `--selftest blink`; `aLongBreakStartsTheSentenceAgain`, `aWordYouPickedIsWhereItStarts` |
| v1.1, 2026-12-23 | A lone `「` or `–` flashed up as a word: 4,052 in five books | `an_opening_mark_on_its_own_joins_the_word_after_it`, `a_spaced_closing_mark_keeps_the_full_stop` |
| v1.1, 2026-12-23 | Nodding off read to the end of the book and saved over the place | `noKeyForALongTimeStopsAtTheChapterEnd`, `aKeyPressStartsTheNodOffClockAgain` |
| v1.1, 2026-12-23 | A stray chapter jump lost the word | `aStrayChapterJumpCanBeUndoneToTheWord`; `--selftest premium` |
| v1.1, 2026-12-23 | One setting this version doesn't know would have reset them all, the watched folder too | `aChoiceThisVersionDoesntKnowTakesItsDefaultAndKeepsTheRest` |
| v1.1, 2026-12-23 | Faint text was under 4.5 to 1 | `everyThemeCanBeRead` |
| v1.1, 2026-12-23 | An animation could cover the word or eat a key | `--selftest premium` presses Space, Esc and letters in the middle of them |
| v1.1, 2026-12-23 | The last page said "1 min left". Seen in a still | `--selftest themes`, by eye |
| v1.1, 2026-12-23 | The opening cover showed at full size for one frame, then jumped back. Seen in the film, frame by frame | `--selftest premium`: "the cover doesn't flash up where it's going" |
| v1.1, 2026-12-23 | The closing cover landed on a copy of itself | `--selftest premium`: "isn't there twice" |
| v1.1, 2026-12-23 | Yellow titles were taken for the red letter by the check that measures it. The letter hadn't moved | `--selftest anchor` tells them apart, and still fails if the letter is nudged by 0.3 pt |
| v1.1, 2026-12-23 | Change chapter, nod off, and `b` went back to the chapter before the change. Found reading the code | `noddingOffAfterAChapterJumpGoesBackToTheNewChapter` |
| v1.1, 2026-12-23 | The 30-minute read stopped at 22 minutes: the new nod-off setting, working. The test now turns it off | `scripts/stress`, soak; a run that stops says why |
| 2026-12-23 | Kyle: the key hints in two rows of little boxes looked unattractive | One plain row that drops keys instead of wrapping; `--selftest themes` at both sizes, by eye |
| 2026-12-23 | A key pressed right after the chapter list closed was lost, 7 times in 10: the search box still had the keyboard | `--selftest premium`: "a key straight after the list closes is never lost" |
| Linux, 2026-12-25 | After a very long word, the next word's red letter was a pixel off: the shrunk drawing left its scale behind | `linux/try hold` puts a long word between every ten, and fails beyond 0.1 px |
| Linux, 2026-12-25 | Two of Kyle's books had no cover: WebP | `linux/try tour` on his books, by eye |
| Linux, 2026-12-25 | A cover's menu vanished when the library was listed again, and the app went on using it after it was gone | `linux/try mouse` opens it five times; its log must have no GTK complaint |
| Linux, 2026-12-25 | Opening the chapter list crashed: nothing was holding on to it | `linux/try keys`, "t opens the chapters" |
| Linux, 2026-12-25 | `linux/build` said "Built" after a failed compile | It stops, and says what failed |
| Linux, 2026-12-25 | Shadows were heavy grey frames in the Paper theme | `linux/try tour` and `card` in all four themes, by eye |
| Linux, 2026-12-25 | A test that looped forever also outlasted its own time limit | The limit runs on a thread of its own |
| Linux review, 2026-12-25 | The installer replaced or deleted someone else's `asteria` link, and left an icon cache that could hide other icons | `linux/test-pack` |
| Linux review, 2026-12-25 | The menu entry failed from a home folder with odd characters in its name | `linux/test-pack` installs into one and launches it |
| Linux review, 2026-12-25 | Settings, once opened, rebuilt itself every few seconds while reading | `linux/try settings`: "closed, it does nothing while a place is saved" |
| Linux review, 2026-12-25 | Letter keys and shortcuts did nothing on a Russian or Greek keyboard | `linux/try layout` |
| Linux review, 2026-12-25 | A title as long as a novel would freeze the library | `linux/try safety`, with a 900,000-letter title |
| Rust, 2026-12-30 | The check for the red letter passed while looking at one word a thousand times: a jump to a pause lands back on the word before | `--selftest anchor` fails if it doesn't move on, and prints how many words were different |
| Rust, 2026-12-30 | The same check took the minimap's red mark for the letter | It looks only left of the minimap |
| Rust, 2026-12-30 | A failed import didn't say why, its close mark was an empty box, and "Replace All" was a tall oval | `--selftest look --shelves`, by eye |
| Rust, 2026-12-30 | The end page had no cover | `--selftest look --tour`, by eye |
| Rust, 2026-12-30 | Text looked thinner and tighter than the Swift app's: macOS swells light letters on a dark page, and gives small text a wider cut. Titles had three quarters of the ink | The same words measured in pictures of both apps: widths within a pixel or two, titles' ink within 2% |
| Rust, 2026-12-30 | Slint's notice was white on white in Paper when the Mac is in dark mode | `--selftest look --tour --theme paper`, by eye |
| Rust, 2026-12-30 | A book opened part way through a chapter left its minimap scrolled further than it need be | `crates/app/tests/map.rs` |
| Rust, 2026-12-30 | A word wider than the page was cut off under the big word | `a_word_wider_than_the_page_is_broken_to_fit` |
| Rust, 2026-12-30 | Words on the theme tiles were blurred, drawn before the window knew its screen | `--selftest look --tour`, by eye |
| Rust, 2026-12-30 | "End of the chapter" stayed set while reading went on; a kill could lose just over 5 seconds; a novel-long title froze the library | `scripts/prove-rust chapterend resume safety` |
| Rust, 2026-12-30 | A self-test whose app quit half way counted as a pass | `scripts/prove-rust` wants the closing PASS line and no FAIL |
| Rust, 2026-12-30 | An unfinished build run by hand with no `ASTERIA_HOME` opened Kyle's real library for about two minutes. Nothing in it changed: same checksums, no newer file | A build still in Cargo's folder refuses to start without one: `crates/app/tests/launch.rs`, and by hand on the release build |
| Rust on Linux, 2026-12-30 | Ctrl+W, Ctrl+Q and Ctrl+M did nothing while Settings was in front: there's no menu bar to hear them. The self-test missed it by always typing into the main window | `--selftest settings` types into whichever window is in front |
| Rust on X11, 2026-12-30 | The sample in Settings could go on playing after the window was closed | `--selftest settings`, "closed, it does nothing" |
| Rust, 2026-12-30 | The scrolling row failed for the test runner's sake, and was put down to a busy Mac. It brought the window forward every second | It does so once. A failure that comes at even gaps isn't load |
| Rust on Linux, 2026-12-30 | Self-tests that click a button by its name couldn't find any, so seven failed for the test's sake and hid the two faults above | They read the screen reader's tree, over D-Bus |
