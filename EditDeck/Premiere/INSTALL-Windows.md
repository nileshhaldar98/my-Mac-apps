# Edit Deck for Premiere Pro — Windows

> ⚠️ **The Windows build is untested.** It was built on a Mac. Try it on a test project first and report anything that doesn't work.

## Install
1. Close Premiere Pro.
2. Unzip **Edit Deck for Windows.zip** (right-click → *Extract All*). Don't run it from inside the zip.
3. Double-click **Install Edit Deck.cmd**. No admin password needed. If Windows SmartScreen warns you, click *More info → Run anyway*.
4. Open Premiere Pro → **Window › Extensions › Edit Deck**. The first time, Edit Deck asks where to keep your asset library (default: `Videos\Edit Deck Library`).

The installer copies the panel to `%APPDATA%\Adobe\CEP\extensions\com.editdeck.panel` and sets `PlayerDebugMode = 1` under `HKEY_CURRENT_USER\Software\Adobe\CSXS.9`–`CSXS.14`, so Premiere loads the unsigned panel.

## Optional tools
Captions, proxies, beat markers, LUT previews and downloads need command-line tools. Install them with **winget** (built into Windows 10/11):
```
winget install Gyan.FFmpeg
winget install yt-dlp.yt-dlp
```
For captions, put `whisper-cli.exe` (from the whisper.cpp releases) in `%APPDATA%\Edit Deck\bin` or anywhere on your PATH. Restart Premiere after installing tools.

## What's different on Windows
- Settings live in `%APPDATA%\Edit Deck`. LUTs go to `%APPDATA%\Adobe\Common\LUTs\Creative`, templates to `%APPDATA%\Adobe\Common\Motion Graphics Templates\Edit Deck`.
- **Fonts aren't installed automatically.** Windows needs a registry entry per font. Right-click the fonts in your library's *Fonts* folder → *Install*.
- **External drive:** any drive letter other than the system drive (usually C:) counts. Settings → pick the drive → **Use Bin on this drive** creates `E:\Bin`. Keep the same drive letter: Windows may give the drive a different letter in another USB port. You can fix that in *Disk Management*.
- Keyboard shortcuts shown as ⌘ mean **Ctrl** on Windows.

## Uninstall
Double-click **Uninstall Edit Deck.cmd**. Your library, assets and projects are kept.
