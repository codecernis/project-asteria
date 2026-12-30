# CHECKS.md in the Rust app

Each fault in [CHECKS.md](../CHECKS.md) and what would catch it coming back in Rust. A name alone is a `cargo test`; `--selftest NAME` is a row of `scripts/prove-rust`.

This table says which check covers what. It doesn't say the check passes: run it.

## Reading

| Fault | Rust check |
| --- | --- |
| Red letter wandered by up to a pixel; a neighbour painted over its edge | `--selftest anchor`, and `cargo test -p asteria-shell --test word` |
| Yellow titles taken for the red letter | `--selftest anchor` (it looks for red only, left of the minimap) |
| The anchor check looked at one word over and over, or at the minimap's mark | `--selftest anchor` fails if it doesn't move on |
| Anchor self-test crashed past chapter 5 | `--selftest anchor` |
| A short line resumed in the wrong chapter | `a_short_line_does_not_match_in_another_chapter` |
| The screen could sleep mid-chapter | `--selftest keys` and `cards`, by `pmset -g assertions`; on Linux, by a stand-in screen saver |
| Esc left the wrong book selected | `--selftest keys` |
| A repeated word looked frozen | `--selftest blink`, `a_repeated_word_blinks`, `a_blink_never_takes_most_of_a_word` |
| Reading after a break started mid-sentence | `--selftest blink`, `a_long_break_starts_the_sentence_again`, `a_word_you_picked_is_where_it_starts` |
| Nodding off read to the end and saved over the place | `--selftest nodoff`, `no_key_for_a_long_time_stops_at_the_chapter_end`, `a_key_press_starts_the_nod_off_clock_again` |
| Change chapter, nod off, and `b` went back too far | `nodding_off_after_a_chapter_jump_goes_back_to_the_new_chapter` |
| A stray chapter jump lost the word | `--selftest keys` (`b`), `a_stray_chapter_jump_can_be_undone_to_the_word` |
| Saved place on the silent pause at a chapter's end | `every_place_comes_back_to_its_word` |
| Chapter search for 12 didn't put chapter 12 first | `--selftest chapters`, `a_titles_own_number_beats_its_row` |
| `t` in an empty search box closed the list | `--selftest chapters` |
| A key right after the chapter list closed was lost | `--selftest chapters`, 20 times with no wait |
| A chapter that couldn't be read said nothing | `a_chapter_that_cant_be_read_says_so` |
| A status window too tall ran off the screen; very long words | importer tests split them; `a_long_word_shrinks_to_fit_and_the_letter_stays` |
| An animation covered the word or ate a key | `--selftest motion` |
| Opening cover flashed full size; closing cover landed on a copy of itself | `--selftest motion`, one picture at the start of each. A film would be surer |
| A guide line ran through the text under the word | `--selftest safety` measures the gap |
| Small window: paused text lost its current paragraph | `--selftest safety` at 640 by 440 |
| Minimap bars spilled above the strip | `--selftest minimap` |
| Minimap mark left slivers | doesn't apply: Slint redraws the frame, there's no repaint rectangle of ours |
| Last page said "1 min left" | `--selftest look --tour`, by eye |
| End page had no cover | `--selftest look --tour`, by eye |
| Key hints in two rows of boxes | `--selftest look --tour`, by eye |
| Faint text under 4.5 to 1 | `every_theme_can_be_read` |
| Letter keys did nothing on a Russian or Greek keyboard | **no check**: it needs the Mac's keyboard layout changed. `named()` in `app/mod.rs` falls back to the key's place |

## Library, files and settings

| Fault | Rust check |
| --- | --- |
| A v1 `progress.json` must keep its places | `a_version_one_progress_file_still_loads` |
| A missing chosen library folder was made again | `a_missing_library_folder_is_not_recreated`, `--selftest safety` |
| Scrolling 55 covers dropped frames | `--selftest library` |
| Quitting during a watched-folder import lost the files | `--selftest watch` (`arm`, then `pick`) |
| Replacing the open book left the old chapter on the minimap and page view | `--selftest safety` |
| Two copies overwrote each other's places | `--selftest safety` |
| Library folder changed mid-import | `--selftest safety`, `a_new_library_folder_gets_the_books_still_on_their_way` |
| Reset Chapter went to the wrong chapter after a prologue was added | `--selftest safety` |
| Missing folder: import "stopped unexpectedly" | `a_missing_library_folder_is_said_and_not_made_again`, `--selftest safety` |
| A book folder copied in Finder showed twice | `a_pack_copied_in_finder_is_not_a_second_book` |
| Unreadable places or settings replaced by empty ones; second damaged file replaced the first copy; one bad entry lost every place | `a_file_that_cant_be_read_is_never_replaced`, `a_damaged_file_that_cant_be_copied_is_never_replaced`, `a_second_damaged_file_doesnt_replace_the_first_copy`, `one_damaged_place_doesnt_take_the_others`, `--selftest damage` |
| Only one warning when both files were damaged | `--selftest damage` |
| A pack that doesn't add up, or an absurd place, crashed | `a_chapter_that_doesnt_add_up_is_refused`, `a_chapter_whose_first_paragraph_starts_late_is_refused`, `crates/core/tests/absurd_place.rs` |
| Quitting threw away books still importing | `--selftest import`, `crates/core` `quit_check` tests |
| An unknown setting reset them all | `a_choice_this_version_doesnt_know_takes_its_default_and_keeps_the_rest` |
| Settings rebuilt itself while reading; did things while closed | `--selftest settings` ("closed, it does nothing") |
| A failed import didn't say why, its close mark was an empty box, "Replace All" was a tall oval | `--selftest import` (the reason), `--selftest look --shelves` by eye (the shapes) |
| A title as long as a novel froze the library | `--selftest safety` |
| A cover's menu vanished when the library was listed again | GTK only. `--selftest menu` covers the items, not the system's menu on screen |
| Scripts: a failed build kept the old app; a self-test with no home of its own; a locked screen looked like a timing fault; a looping test outlasted its limit; `reimport` crashed off the main thread | `main.rs` refuses a self-test with no `ASTERIA_HOME`, and the self-tests refuse the real library; `scripts/prove-rust` stops on a failed build and a locked screen; each run gives up after 110 s |

## Not covered here

| Faults | Why |
| --- | --- |
| Contents pages, stray "!" pages, footnote markers, status cards and tables, `<pre>`, adverts, translator notes, lone marks, HTML entities and encodings, hostile or damaged EPUBs, huge covers, `[brackets]` in names, terminal control codes, path escapes | The importer's own tests (`tests/`, `src/`), and the importer is the same |
| The rebrand move from the old name, its lock files, linked folders, `scripts/prove-migration`, `scripts/rebrand` | Migration, not ported |
| GTK heavy shadows, GTK menu lifetime, `linux/build`, the Linux installer and menu entry, WebP covers in the GTK app, letter off after a shrunk word on Linux | GTK and Linux packaging. The Linux Rust build (part 6) isn't made yet |
| `scripts/build-app` kept yesterday's app, or deleted the installed one; panic paths named the home folder | The Swift build script. **`scripts/build-rust` needs the same three guards; nothing here checks that it has them** |
| `scripts/scan` misses, a home path in a plan, a stale cargo build after restoring a file | The repo's own scripts and habits, unchanged |
| The test film recorder crashed; the soak test stopped at 22 minutes | Swift test tooling. The Rust timing test turns nod-off off |
