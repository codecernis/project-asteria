<img src="docs/icon.png" alt="Asteria's icon: a falling star" width="96">

# Project Asteria

A reader for webnovels and LitRPG, on Mac and now Linux. It bins the adverts and translator's notes, gives status windows their own screen, and force-feeds you the rest one word at a time, because you have 1,436 chapters left, no self-control, and work in the morning.

**[Download it](https://github.com/codecernis/project-asteria/releases/latest)** for a Mac (Apple silicon, macOS 15 or newer). Read [Install](#install) first, because macOS will object. The [Linux](#on-linux) file isn't out yet.

![Books dropped into the library, words flashing past one at a time, a status window, the page view and the chapter search](docs/demo.gif)

<sub>The books in the demo are made up. The real ones have copyright lawyers.</sub>

## What Is This

You give it an EPUB. It shows you one word, then another word, and keeps doing that until the book is over or the sun comes up. One letter in each word is red and never moves, so your eyes get to sit still for once in their lives.

Regular reading apps make you drag your eyeballs across every line like it's manual labour. Asteria cuts out the commute.

## What It Cleans Up

What's in the EPUB:

```text
Read latest chapters at freenovelplace.com
T/N: "Dog" is a pun here. It isn't funny in English either.
The goblin king fell.¹
[Level Up!]
Name: Dave
Class: Accountant
Strength: 4
Dave checked twice. Still four.
```

What you get:

```text
The goblin king fell.

┌──────────────────────┐
│ [Level Up!]          │
│ Name: Dave           │
│ Class: Accountant    │
│ Strength: 4          │
└──────────────────────┘

Dave checked twice. Still four.
```

It works by spotting patterns, so a new site's nonsense may get through.

## The Good Bits

- **Status windows get their own screen.** If `[Skill Acquired]` means nothing to you, congratulations on your social life.
- **Footnotes and author's notes get binned.** You came for the plot, not the translator's feelings about a pun.
- **Hold Space for half speed,** for when the plot twist deserves better than 0.2 seconds of your attention.
- **A minimap,** like a code editor's, so you can watch the chapter refuse to end.
- **Chapter search,** because nobody has ever scrolled to chapter 847 and felt good about it.
- **It notices when you've nodded off.** Twenty minutes without a key and it stops at the chapter's end. Press **b** to get back to the last thing you were awake for.
- **It remembers your exact word.** Not the chapter, not the page. The word. Your excuses for losing your place are over.
- **Timing drift of 0.0002% over 30 minutes.** Nobody asked for this. You're welcome.
- **Stress-tested with 30,000 random keypresses,** or roughly one cat.

## Why "Asteria"

I name my projects after Greek mythology. Asteria is the Titaness of falling stars, and here the words fall one by one until you look up and it's 4am. She also turned herself into a quail to get away from Zeus, which has nothing to do with the app, but I think about it a lot.

## Install

### On a Mac

You need an Apple silicon Mac on macOS 15 or newer.

1. Download `Asteria-VERSION.zip` from the [latest release](https://github.com/codecernis/project-asteria/releases/latest), open it, and drag Asteria into Applications.
2. Open it. macOS will refuse, because I haven't paid Apple $99 a year to vouch for me.
3. If you're fine with that, go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**. You only do this once per version.

### On Linux

**Not out yet:** the file comes with the 1.1 release. Until then, [build it yourself](#or-build-it-yourself). So far it's only been tested on pretend screens running Ubuntu 24.04. You need an Intel or AMD computer. Fedora 40, Debian 13, Mint 22 and an up-to-date Arch should work too, but I haven't tried them.

1. Download `asteria-linux-x86_64.tar.gz` from the [latest release](https://github.com/codecernis/project-asteria/releases/latest).
2. Open a terminal in the folder it landed in, and run:

   ```bash
   tar xzf asteria-linux-x86_64.tar.gz && cd asteria-linux-x86_64 && ./install
   ```

3. Find Asteria in your apps.

It goes in your home folder, with no admin password. It uses GTK 4.14 or newer and `unzip`, and says so if either is missing. To update, do the same with the new file. To take it out, run `./install --remove`; your books and places stay.

Read **⌘** below as **Ctrl**, and ⌘⌫ as **Ctrl+Backspace**. The covers and panels don't animate on Linux. If the words stutter, [tell me](https://github.com/codecernis/project-asteria/issues) your system, your screen's refresh rate, and whether you're on Wayland or X11.

### Or build it yourself

Like furniture, but with fewer leftover screws. macOS doesn't object to apps you built. You need Rust and Apple's Command Line Tools. Not Xcode. Nobody should need Xcode.

```bash
scripts/build-app --install
```

It lands in `~/Applications`. It has been tested on exactly one Mac: mine.

The Linux file is built on a Mac too, with Docker and Rust, and ends up in `dist/`:

```bash
linux/build x86_64 && linux/pack x86_64
```

## How to use it

1. Add a book: drop an `.epub` on the Asteria window, click **Import**, or press **⌘O**. Several at once is fine. Each shows a bar while it's added, then a cover appears. A book you already have asks **Replace** or **Cancel**, and Replace keeps your place.
2. Click a book, or pick it with the arrow keys and press **Return**. Press **Space** to read. Status windows pause the words and move on by themselves. Tap **Space** to skip one, hold it to keep it open.
3. Tap **Space** to pause. After more than five seconds, it starts the sentence again, because you've forgotten how it began. **Hold** it to read at half speed; let go and it's back to full speed.
4. Tap **m** to show or hide the minimap, the strip at the right. **Hold** it for a big view of the page around you. Click a word there to jump to it. Click or drag on the strip to jump too.
5. Press **t** for the chapter list. Type a number or a word to find a chapter, then **Return**.
6. Right-click a book for its menu: Open With, reset progress, Re-import, Delete. **Esc** goes back to the library. Quit whenever you like; it reopens at the same word, and **Space** starts that sentence again.

| Key | Does |
| --- | --- |
| **Space**, tap | Play. While playing, pause. On a status window, skip it |
| **Space**, hold | While playing, half speed until you let go. On a status window, keep it open |
| **←** **→** | Speed down or up by 25 wpm |
| **↑** **↓** | Text bigger or smaller |
| **⌘+** **⌘−** | Text bigger or smaller |
| **[** **]** | Back or forward one sentence |
| **h** / **l** | Previous or next chapter |
| **j** / **k** | Back or forward one word |
| **b** | Back to where you were reading before a jump; again, and you're where you jumped to |
| **Return** | Pause or play, on a status window too |
| **t** | Chapter list |
| **m**, tap | Show or hide the minimap |
| **m**, hold | Big view of the page; click a word to jump. Reading stops while it's open |
| **Esc** | Close what's open, or go back to the library |

In the library:

| Key | Does |
| --- | --- |
| **← → ↑ ↓** | Move between books |
| **Return** | Open the book |
| **⌘O** | Import books |
| **⌘⌫** | Delete the book, to the Trash |
| **⌘,** | Settings |

- Capital letters work too.
- **j** and **k** pause the words, then step. At the edge of a chapter they stop. Stepping onto a status window shows it; step again to move past it.
- Switching to another window pauses reading and saves your place. It doesn't start again by itself; press **Space**.
- Each book remembers its own speed. The text size is remembered too.
- Deleting a book moves it to the Trash. Your EPUB file and your reading place are kept.

## Settings and the watched folder

**⌘,** opens Settings, in three tabs:

- **Reading:** the speed a new book starts at, how long to rest at punctuation, how long status windows stay up (or until you press Space), stopping at each chapter's end, and stopping if you nod off. A sample at the top reads itself out at whatever you pick.
- **Appearance:** four themes (Mocha, Night, Everforest, Paper), three typefaces, text size, and what to show around the word.
- **Library:** the library folder (changing it moves nothing) and the watched folder.

None of it needs a book imported again. On a Mac, animations follow **Reduce Motion**.

Turn on **Watched folder** and pick one, and any new `.epub` put in it is imported by itself. Files already there when you switch it on are left alone.

## Working on it

| Command | Does |
| --- | --- |
| `scripts/test` | Runs the Rust and Swift tests |
| `scripts/build-app --install` | Builds the app and puts it in `~/Applications` |
| `scripts/build-app --zip` | Builds the app and packs it for a release, as `dist/Asteria-VERSION.zip` |
| `scripts/rebrand` | Renames the project to Asteria; safe to run again |
| `scripts/prove-migration` | Proves the move from the app's old name loses nothing |
| `scripts/prove` | Re-runs the evidence in `PROOF.md` (about 14 minutes, opens the app) |
| `scripts/stress` | Stress tests: 30 minutes of reading, 10,000 random keys, bad files, missing folders (about an hour, opens the app) |
| `scripts/make-books DIR` | Writes the test EPUBs `scripts/stress` uses: 50 small books, one huge one, five broken ones, and the five in the film |
| `swift scripts/demo-gif.swift proof/demo/demo.mp4 docs/demo.gif` | Cuts the demo at the top of this page from the film |
| `scripts/scan` | Checks every commit for secrets, books and home paths before a push |

- `src/` is the book compiler (Rust, no crates). `player/` is the app: SwiftUI and Core Text on the Mac, GTK 4 on Linux, one reading engine under both. No Xcode needed.
- Books and reading places live in `~/Library/Application Support/Asteria/`, or `~/.local/share/asteria/` on Linux. Tests and stress runs use a folder of their own, never that one. The first launch brings the library across from the app's old name.
- [Spec](docs/superpowers/specs/2026-12-17-asteria-handover.md) · [Plan](docs/superpowers/plans/2026-12-17-asteria.md) · [Decisions](DECISIONS.md) · [Checks](CHECKS.md) · [Ideas](IDEAS.md)

## Licence

[MIT](LICENSE)
