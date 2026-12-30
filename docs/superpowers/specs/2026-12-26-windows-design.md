# Asteria for Windows 11

**Nothing here is built, and phase 1 waits for Kyle's word.** Kyle asked for a Windows 11 port and will test it on his own desktop once he's back from holiday. He asked for the plan before any testing. Written so a fresh session could build from it alone.

## Goal

Someone with a Windows 11 PC downloads one zip, unpacks it, runs `Asteria.exe`, drops in an EPUB and reads it to the end over several days, with the words, keys, looks and saved places of the Linux version.

It's for anyone, friends or strangers, who finds it on GitHub.

**Not building:** a second reading engine, the Microsoft Store, automatic updates, an ARM download, Windows 10, paid signing, syncing, features the Mac doesn't have.
**Left out, as on Linux:** the cover-opening and panel animations, the demo film, moving a library from the app's old name.
**It has failed if** the Mac or Linux app behaves differently, a saved place is ever lost, or fixing the cleaner or the engine means doing it twice.

## What Kyle decided

- Windows 11, tested on his own desktop after his holiday.
- The plan comes first, then testing.
- It's for anyone, not only friends. No Windows 10.
- Unsigned is fine. It's open source, and people on GitHub who want it know how to handle the warning. The app comes first.

Everything else here is the builder's call, for him to veto.

## Approaches

| Way | Trade-off |
| --- | --- |
| **The Linux version's GTK screens, built for Windows (picked)** | About 3,700 lines of screens and tests serve both systems. GTK has to come in the zip, and won't look native |
| New screens in Windows' own toolkit | Looks most at home. A third set of screens to write and keep in step |
| The Linux file inside Windows (WSL) | No porting. Each person sets up Linux first, and words would reach the screen through a remote-desktop link, a poor fit for exact timing |

## What is known

Read at the source on 2026-12-26. **None of it has been run on Windows.**

| Question | Found |
| --- | --- |
| Can GTK's loop run Swift's main queue there? | The hook exists: `_dispatch_get_main_queue_handle_4CF` returns a Windows event, where Linux gives a file descriptor. GLib can wait on one, through `GPollFD` |
| Is there a ready-made GTK? | Yes: gvsbuild 2026.12.0 has GTK 4.24.2 for Intel/AMD, a 291 MB zip with developer files in it |
| Can it load our typefaces? | Pango has `pango_font_map_add_font_file`, with a Windows version |
| Which Swift? | 6.4.4, the version the Linux build uses |
| Where to build with Kyle away? | GitHub rents Windows machines. The current image has Visual Studio 2022 and Rust. It's Windows Server, not Windows 11 |

**Not known:** whether Swift links with this GTK, whether words land on time, how big the zip is, whether the rented machine can show a window.

## Structure

`Asteria/Linux/` becomes `Asteria/Gtk/`, moved with `git mv` and used by both. `Package.swift` treats Windows like Linux and leaves out `Mac/`. A new `windows/` folder holds the build, pack and test scripts, as `linux/` does.

| Part | Linux now | Windows |
| --- | --- | --- |
| Main queue, `Desktop.swift` | `g_unix_fd_add` | A GLib source waiting on the event |
| One copy at a time, `SingleInstance.swift` | `flock` | The lock file opened with no sharing |
| Quit signals, `main.swift` | `g_unix_signal_add` | Left out. Closing the window and logging out must still save |
| Typefaces, `Theme.swift` | fontconfig | `pango_font_map_add_font_file` |
| Library | `~/.local/share/asteria` | `%LOCALAPPDATA%\Asteria`, in the app and the importer |
| Finding a folder's real path, `Pack.swift` | Climbs until `/` | Must also stop at `C:\`, or it could loop forever |
| Is a process alive, `pack.rs` | `/proc` | Ask Windows |
| Covers, `cover.rs` | The app with `--cover` | The same, as `Asteria.exe` |
| Unpacking, `epub.rs` | `/usr/bin/unzip` through a link | Windows' own `tar.exe`, if it passes phase 1. No link needed |

**If `tar.exe` fails** on Chinese names, odd names or size limits, the importer gets a small unpacker of its own in Rust, for Windows only. Still no crates.

**Windows' own traps**, each needing a test:
- Neither opening the app nor importing a book may flash a black console window.
- A chapter file called `aux.xhtml` or `con.xhtml`, names Windows reserves, fails with a clear message or works. It never hangs.
- Swapping in a new copy of a book while something else, such as a virus scanner, has the old one open: try again, then say so. The old copy stays.
- A cancelled import leaves no `tar.exe` running.
- A user name with spaces or Chinese letters in it.

## What the reader sees

The Linux version's layout, themes, wording and keys. Delete goes to the Recycle Bin. Books come in by button, Ctrl+O or drop.

`asteria-windows-x86_64.zip` holds `Asteria.exe`, the importer, GTK, Swift's own files, fonts, licences and `README.txt`. No installer and no administrator password. To update, replace the folder. To remove it, delete the folder; books and places stay.

GTK's licence (LGPL) means its text and a pointer to its source go in the zip. On Linux it came with the system, so this is new.

**It won't be signed,** so Windows may warn, and where Smart App Control is on it may block the app with no way past. The README has to say so. It must not tell people to turn that protection off. Because strangers will download it, the release page gives the zip's SHA-256, and the README says how to build it and where to report a problem.

## Phases

Each ends at a checkpoint where work stops until Kyle says go.

### 1. Prove it, while Kyle's away

A throwaway, on `spike/windows`, built on a rented GitHub machine. It needs a temporary private repo, `asteria-windows-test`, as Linux had. Creating it and pushing to it need Kyle's yes.

1. A workflow that installs Swift 6.4.4 and unpacks gvsbuild's GTK, both on the rented machine only.
2. `PlayerCore` builds and its tests pass.
3. A GTK window opens from Swift, and a task, a timer and a background job all come back while words play.
4. A word is drawn in Literata, loaded from a file. A screenshot is looked at.
5. `tar.exe` unpacks `linux/test/names.epub`, whose names are the hard case.
6. The proof writes when each word was due and when it was shown. It's packed as a zip and started in a fresh job with no Swift or GTK installed. Its size is written down.

**Go on if** 1 to 4 and 6 work. **Stop and rethink if** Swift can't link with GTK or the main queue can't be made to run. A failed 5 only means writing the unpacker.

### 2. The importer, while Kyle's away

Useful whichever screens win. Test first, on the rented machine.

1. Home folder, process check, unpacking and covers, behind `cfg(windows)`.
2. The Rust tests run on Windows. They call `zip`, `sips` and Unix links today, so the helpers need Windows versions.
3. The 20 hostile books from `scripts/make-books` give the same messages and the same files as on the Mac.
4. The Mac's output stays byte for byte the same.

### 3. Ten minutes on Kyle's desktop, when he's back

He unpacks the phase 1 zip and runs it. It plays words for five minutes and writes a timing file.

- **Smooth:** go on to the app.
- **Not smooth:** fix the timing before any screens are ported, or rethink the toolkit.

Worth noting then: processor, refresh rate, screen scaling, and what Windows said about the unsigned download.

### 4. The app

1. Rename the folder and add the Windows parts. The Mac's tests and all of `linux/try` still pass.
2. First readable version: import, library, reader, status windows, saved places. Handed to Kyle at once.
3. The rest: minimap, page view, chapters, menu, settings and themes, watched folder.
4. The self-tests run on Windows.

### 5. Kyle reads on it

A few days of real reading on his desktop. What he finds gets fixed, each with a check in `CHECKS.md`.

### 6. Finish

Proof, README and release notes, then merge and release, each on Kyle's word. It ships after 1.1 and doesn't hold up Linux.

## Done means

- [ ] `scripts/test` passes on the Mac, `linux/try` on Linux, and Kyle's five books import byte for byte as before
- [ ] The engine's and importer's tests pass on Windows
- [ ] Every key in the README's tables works, by script
- [ ] The red letter stays within 0.1 px over 1,000 words
- [ ] Five minutes at 400 wpm on Kyle's desktop: the last minute's words are no later than the first's, within one frame
- [ ] Killing the app or the importer at any moment loses no book, and no more than 5 seconds of place
- [ ] Logging out of Windows while reading keeps the place
- [ ] A library copied from the Mac opens at the same word
- [ ] Hostile books are refused as on the Mac, and each trap above has its test
- [ ] Every screen looked at in all four themes, at 100%, 150% and 200% scaling
- [ ] Speed measured on Kyle's desktop, the same things as `linux/bench`: importing, launching, memory and processor use while reading
- [ ] The zip runs on a Windows 11 PC with nothing else installed, as an ordinary user
- [ ] Kyle reads for a few days and says it's smooth. Only he can tick this

## Downloads

Phases 1 and 2 put nothing new on this Mac except the packed result. The rented machine fetches these:

| What | From | Size |
| --- | --- | --- |
| Swift 6.4.4 for Windows | swift.org | Not checked |
| GTK 4.24.2, built by gvsbuild | github.com/wingtk/gvsbuild | 291 MB |

GitHub's free plan has 2,000 minutes a month for private repos, and its billing page counts Windows minutes double. Building on Kyle's desktop later would need Swift and Visual Studio's build tools there, so that gets asked first.

## Left to the builder

File names, how the Windows parts divide between files and `#if`, how the scripts are written. Calls go in `DECISIONS.md`. Each phase gets its own task list when it starts, because phase 1's result shapes the rest.
