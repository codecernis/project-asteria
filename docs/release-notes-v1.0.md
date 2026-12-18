Asteria 1.0: a Mac app that shows you an EPUB one word at a time, so you can finally get through chapter 847.

## What's in it

- One word at a time, with one red letter that never moves, so your eyes stay put.
- Status windows (`[Skill Acquired]` and friends) get their own screen. Footnotes and translator's notes get binned.
- Hold **Space** for half speed. **←** **→** change the speed by 25 wpm.
- A minimap of the chapter, a chapter search on **t**, and **H J K L** to move around.
- It remembers your exact word in every book, and reopens there.
- Drag-and-drop import with covers, and a watched folder that imports new books by itself.

## Install

There's no download: you build it yourself. You need macOS 15 or newer, Rust, and Apple's Command Line Tools (no Xcode).

```bash
git clone https://github.com/codecernis/project-asteria.git
cd project-asteria
scripts/build-app --install
```

It lands in `~/Applications`.

## Known issues

- It has been tested on one Mac, running macOS 27.
- A book close to the 200 MB text limit takes about 5 GB of memory to import.
- A hostile EPUB that lies about its size is refused, but only after its text is unpacked to the temp folder, which it can fill first. The temp files are deleted once it's refused.
- An HTML attribute with a `>` in it and no space before the next attribute (`title="5 > 3"class="x"`) puts a bit of tag text into the book.
- If the reading places file and the settings file are both damaged, only the places warning shows.

MIT licence.
