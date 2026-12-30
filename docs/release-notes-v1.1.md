Asteria 1.1: your own pace, four themes, a book that opens like one, and a first version for Linux.

It includes everything in [1.0.2](https://github.com/codecernis/project-asteria/blob/main/docs/release-notes-v1.0.2.md), which wasn't released by itself: more kinds of status window, and repeated words that blink.

## Install

**Mac** (Apple silicon, macOS 15 or newer)

1. Download `Asteria-1.1.0.zip` below, open it, and drag Asteria into Applications.
2. Open it. macOS will refuse, because the app isn't notarised by Apple.
3. If you're fine with that, go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.

**Linux** (Intel or AMD; Ubuntu 24.04, Fedora 40, Debian 13 or newer)

1. Download `asteria-linux-x86_64.tar.gz` below.
2. Open a terminal in the folder it landed in, and run:

   ```bash
   tar xzf asteria-linux-x86_64.tar.gz && cd asteria-linux-x86_64 && ./install
   ```

3. Find Asteria in your apps. `./install --remove` takes it out again; your books and places stay.

It needs no admin password.

## New on Linux

- **The same reader:** the same cleaning, pacing, themes, settings, minimap and saved places as the Mac. The keys are the Mac's, with **Ctrl** for **⌘**.
- **Not the same:** covers and panels don't animate, and the Serif and Rounded typefaces are Literata and Nunito, because Apple's can't be shared.

## New

- **Settings has three tabs and a live sample.** Choose how long to rest at punctuation, how long status windows stay up (or until you press **Space**), and whether to stop at each chapter's end.
- **Four themes:** Mocha, Night (true black), Everforest and Paper (light). Three typefaces. Guide lines, key hints and everything but the word can be hidden.
- **It stops if you nod off.** After 20 minutes without a key, reading stops at the end of the chapter instead of going on to the end of the book.
- **b goes back** to the word you were reading before a chapter jump, a click on the map, or nodding off.
- **Return pauses,** on a status window too.
- **Paused, you see where you are in the whole book:** chapter, percentage and hours left.
- **Movement:** covers open into their book and close back, the ring slides between covers, and panels, switches and numbers move. Keys never wait for any of it, and Reduce Motion turns it into short fades. Mac only.
- A last page when a book ends.

## Changed

- Red now only means your place. Scene titles are yellow, errors are orange.
- Words start slowly after a status window, and a scene break is long enough to notice.
- The library fills the window's width. Picking the chapter you're already in keeps your place.
- An error message closes when you click it. Cut, copy, paste and select all work in the chapter search, and ⌘⌫ there no longer offers to delete the book.

## Fixed

- An opening bracket or dash with a space after it no longer flashes up as a word of its own. Import a book again and choose **Replace** to get this; your place is kept.

## Known issues

- Going back to 1.0.2 or older drops the new settings the next time it saves.
- The Mac version has been tested on one Mac, running macOS 27.
- The Linux version has only been tested on pretend screens, on Ubuntu 24.04, not yet on a real one. If the words stutter, [open an issue](https://github.com/codecernis/project-asteria/issues) with your system, your screen's refresh rate, and whether you're on Wayland or X11.
- Fractional scaling, touchscreens, screen readers, and Chinese, Japanese and Korean text haven't been tried on Linux.

MIT licence.
