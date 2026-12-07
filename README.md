# AMS Shortcut Overview

<img src="Docs/icon-1024.png" width="96" align="right">

A small Mac menu bar app that puts the keyboard shortcuts you are learning on your desktop: one colour card per app, along the bottom of the screen (a second row above when they do not fit), behind your windows. Tick a shortcut when you know it and it is hidden from the card (it stays in your list); two weeks later it comes back once to check you still know it. Nothing is ever deleted: "Remove" only moves a shortcut or an app to a Removed page, and you can bring it back.

- Starts with 8 shortcuts each for Obsidian, Raycast, Autodesk Fusion, Finder and Xcode; Safari, Mail, Notes and Alfred (8 each) are ready-made too and wait in "Add ready-made app" (Alfred is on your list since 0.7).
- Top panel (0.8): a second panel at the top of the screen with headings you name and colour yourself, and single shortcuts you pick from any card; drag it by its strip, resize it by its corner.
- Counts your learned shortcuts per week and the weeks in a row.
- Your list is safe: a safety copy, one dated copy per day for 30 days, and a warning if saving fails. Since 0.9 a damaged file is put aside whole, an outside change is kept as its own file instead of being overwritten, and a list from a newer version is never changed by an older one.
- Export my list (Settings): one file with everything, saved wherever you like, as your own copy.
- Bring a list back in (Settings, 0.6): read an exported file back, after a question, with your list from before kept as a safety copy and an Undo button.
- Add your own from the menu bar or the + on a card; any app gets its own colour, picked from a small "Colour" menu (0.9).
- Day and night colours. Nothing leaves your Mac.

Build: `Tools/install.sh` (needs XcodeGen). Rules and tests: `Core` (`swift test`). Details: [Docs/SPEC.md](Docs/SPEC.md).
