ASTERIA FOR LINUX

A reader for webnovels. Give it an EPUB and it shows you one word at a time.

INSTALL
  Open a terminal in this folder and run:   ./install
  Then find Asteria in your apps. It goes in your home folder: no admin password.
  To take it out:   ./install --remove     Your books and places stay.
  To only try it:   ./asteria

NEEDS
  An Intel or AMD computer with Ubuntu 24.04, Fedora 40, Debian 13 or newer, or an
  up-to-date Arch, Mint 22 and the like. It uses GTK 4 (4.14 or newer) and unzip.
  If something's missing, ./install says so.

READ
  Drop EPUB files on the window, or click Import. Then:
    Space            read, and pause. Hold it for half speed.
                     On a status window: tap to skip it, hold to keep it
    Return           pause or read
    Left, Right      slower, faster
    [ and ]          a sentence back, a sentence on
    j and k          a word back, a word on
    h and l          the chapter before, the next one
    Up, Down         text size
    t                chapters: type to search
    m                minimap. Hold it to see the page
    b                back to where you were
    Esc              library
    Ctrl+O import    Ctrl+, settings    Ctrl+Q quit
    Ctrl+Backspace   delete the chosen book, to the Trash
  Right-click a book for its menu.

IF THE WORDS STUTTER
  That's what I most want to hear about. Tell me your system, your screen's refresh
  rate and whether you're on Wayland or X11.

UPDATING
  Unpack the new one and run ./install again. Books and places stay.

Your library is in ~/.local/share/asteria. Asteria never goes online.
