# Decisions

Calls made by the builder. Kyle can overrule any of them.

| Call | Why |
| --- | --- |
| No Xcode | The Command Line Tools build and test this app. Only SwiftUI's `@State` macro needs Xcode, so the code uses `@Observable` instead |
| No Rust crates | macOS ships `unzip`, and these books' XHTML is simple. Nothing to download or keep updated |
| Own repo at `~/developer/project/speed-reader`; `kyle-cli book` is a thin wrapper | The config repo's runtime code is Python stdlib only, and it's live. A Rust and Swift app doesn't belong in it |
| A pack is a folder with one JSON file per chapter | Lord of Mysteries is 2.7M words. The player loads one chapter at a time, so opening is instant |
| `message` means `「…」` and `【…】` paragraphs | The spec named the tag without defining it. The ORV books use these thousands of times, for story text and special voices |
| Cards are `<fieldset>`, `div.box`, or a `[Title]` line followed by 2+ `Key: value` lines | That's how the real books mark status windows |
| A line counts as boilerplate if it repeats at the top or bottom of 25%+ of chapters | Catches "Read Comments", "Discord" and the translator's name without a hard-coded list. Sound effects mid-chapter are safe |
