# Linux smoothness test (throwaway)

One question: can words flash smoothly on Linux, drawn from Swift with the Mac's own reading engine? Not part of the app. Delete it once the port's design is settled.

| Script | Does |
| --- | --- |
| `build [arm64\|amd64]` | Builds `out/flash-ARCH` in Docker (Colima), from `Sources/` and a patched copy of `player/Sources/PlayerCore` |
| `measure [ARCH] [SECONDS]` | Runs it on pretend Wayland and X11 screens, then sends it real key presses |
| `control` | Missed frames with no drawing, words, a plain fill, and a redraw every frame |
| `test-engine` | Runs the engine's unit tests on Linux |
| `pack` | Makes the friends' copy, `out/asteria-smoothness-x86_64.tar.gz` |
| `test-pack` | Unpacks and runs the friends' copy as an ordinary user. Its timings mean nothing: the processor is emulated |

## What it found, 2026-12-25

Swift 6.4.4 and GTK 4.14.5 on Ubuntu 24.04, ARM, in a virtual machine drawing in software.

- **The engine compiles on Linux.** Without `Migration.swift`, which Linux doesn't need, two lines had to change: `import CoreGraphics` in `MinimapLayout.swift`, and `URL.applicationSupportDirectory` in `Pack.swift`. Its unit tests pass there, 142 of 142; the migration's own tests are left out.
- **The red letter holds still:** centred within 0.05 px over 34 words, drawn at 2x. The Mac's limit is 0.1.
- **Drawing a word is cheap:** usually 0.6 to 0.8 ms, 6 ms at worst. A 60 Hz frame is 16.7 ms.
- **Keys work,** including letting go of Space, checked on X11.
- **On pretend Wayland,** at 400 wpm, 95% of words appeared within 13 to 16 ms of their usual spot, 23 ms at worst.
- **About one frame is skipped for each new word on that screen.** A plain colour fill does the same (51 skipped, against 45 for words and 3 for no drawing, in 12 seconds), so it isn't the word drawing.
- **The friends' copy** (Intel/AMD, needs glibc 2.38 and GTK 4) unpacks, runs, takes keys and shows its results on Ubuntu 24.04. Fedora, Debian and Arch weren't tried.

**Not shown:** smoothness on a real screen or graphics card. That's what the friends' copy is for.
