# CLIPSTACK

A native macOS menu-bar clipboard manager built with Swift, SwiftUI and AppKit. It saves everything you copy, including while its window is closed, and keeps it only on your Mac.

## Requirements

- macOS 14 Sonoma or later (built for Apple silicon, e.g. M1)
- Apple Command Line Tools. Install them with `xcode-select --install`. You don't need Xcode.

## Build & install

```bash
bash build.sh
```

The script compiles the app with `swiftc`, creates the icon, ad-hoc signs the app, installs it to `/Applications` (or to `~/Applications` if `/Applications` isn't writable) and opens it.

To remove it, run `bash uninstall.sh`. The script asks before it deletes your history.

## Usage

- CLIPSTACK lives in the menu bar. Monitoring starts on launch.
- Copy anything with ⌘C. Text, links, email addresses, code, rich text, images (PNG, JPEG, TIFF) and Finder files are all saved.
- Press **⌘⇧V** to open the history. The search field gets focus automatically, so you can start typing right away.
- To put an item back on the clipboard, press **Return**, double-click it, or click its Copy button. Then press ⌘V wherever you want it. CLIPSTACK never pastes for you.
- Closing the window only hides it. To stop monitoring, use the menu bar icon › **Quit CLIPSTACK**.
- To start CLIPSTACK automatically, go to Settings › General › **Launch at Login**. If macOS asks, approve it in System Settings › General › Login Items.

## Shortcuts

| Shortcut | Action |
|---|---|
| ⌘⇧V (global) | Open or close the clipboard history |
| ⌃⌥⌘P (global) | Pause or resume monitoring |
| ↑ / ↓ | Move the selection |
| Return | Copy the selected item and close the window |
| Esc | Close the window |
| Delete | Delete the selection (when search is empty, or with ⌘) |
| ⌘P | Pin or unpin |
| ⌘-click / ⇧-click | Select several items |
| ⌘, | Settings |

You can change both global shortcuts in Settings › Shortcuts. While CLIPSTACK is running, ⌘⇧V replaces "Paste and Match Style" in some apps.

## Privacy

- Everything stays on your Mac, in `~/Library/Application Support/ClipStack` (SQLite plus an `images/` folder). There is no network access, analytics or tracking.
- The database is not encrypted. It has `0600` permissions, so only your user account can read it. Turn on FileVault to encrypt it at rest.
- Clipboard content is never saved when:
  - an app on the excluded list is frontmost (password managers are excluded by default)
  - the item is marked concealed or transient (nspasteboard.org markers)
  - the sensitive filter matches it (private keys, AWS/GitHub/Slack/`sk-` keys, JWTs, Luhn-valid card numbers)
- You can pause monitoring at any time. Anything you copy while paused is never saved.
- Recent macOS versions may ask whether CLIPSTACK can read content from other apps ("Paste from Other Apps"). Choose **Allow**. CLIPSTACK never tries to get around these prompts.

## Limitations

- macOS doesn't notify apps when the clipboard changes, so CLIPSTACK checks the pasteboard's change counter about every 0.35 s. If you copy several things faster than that, only the last one is saved.
- The source app is a best guess: it's whichever app was frontmost when the change was noticed.
- When a copy contains text, the text is what gets saved (with its rich text formatting, if any). Images are saved only when there's no text. File copies save file references (paths), not the files themselves. If a file is later moved or deleted, it can't be restored.
- Text items larger than 2 MB, rich text larger than 512 KB and images larger than 30 MB are skipped.
- The list shows the newest 400 matches. Search always runs over the full history.
- The app is ad-hoc signed. Each rebuild can make macOS ask for Login Item or paste permission again.

## Copies from iPhone / iPad

CLIPSTACK saves items you copy on your iPhone or iPad using Apple's **Universal Clipboard**.
They're labelled "iPhone / iPad" and listed under **From iPhone** in the sidebar.

Requirements: the same Apple ID on both devices, Wi-Fi and Bluetooth on, and Handoff enabled
(Mac: System Settings › General › AirDrop & Handoff · iPhone: Settings › General › AirPlay & Continuity).
The Mac must be awake and nearby. Universal Clipboard items expire after about 2 minutes, but
CLIPSTACK saves them within a second, so they stay in history.
You can turn this off in Settings › Clipboard.
