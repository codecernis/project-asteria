Asteria 1.0.1: now with a download, so you no longer have to build it yourself.

## Install

You need an Apple silicon Mac on macOS 15 or newer.

1. Download `Asteria-1.0.1.zip` below, open it, and drag Asteria into Applications.
2. Open it. macOS will refuse, because the app isn't notarised by Apple.
3. If you're fine with that, go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**.

Or build it from source, as the README says. Your books and places carry over from 1.0.0.

## Fixed

- HTML attributes with no space between them (`title="5 > 3"class="x"`) no longer put tag text into the book.
- An EPUB that lies about its size is stopped while it unpacks. Before, it could fill the disk first.
- If your reading places and your settings are both damaged, Asteria now says so about both.

## Known issues

- It has been tested on one Mac, running macOS 27.
- A book close to the 200 MB text limit takes about 5 GB of memory to import.

MIT licence.
