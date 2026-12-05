# Edit Deck — Installation

Edit Deck is a dockable panel for Adobe Premiere Pro on macOS. It gives you
quick edits, 91 free Deck FX effects and text animations, and an asset library
that installs what you paste into it. It also has LUTs, guides and safe areas,
reusable projects and a link downloader.

## Requirements

| What | Version / note |
|---|---|
| macOS | 13 or newer (Apple silicon or Intel) |
| Adobe Premiere Pro | 2022 (v22) or newer. Built and tested on **27.0** |
| ffmpeg *(optional)* | LUT before/after previews, MP3 downloads |
| yt-dlp *(optional)* | Only for the **Get** (download) tab |

## Install (recommended): the installer

1. Quit Premiere Pro.
2. Open **Edit Deck.dmg** and double-click **Edit Deck Installer.pkg**.
   The installer isn't notarised, so the first time macOS may block it. If so,
   right-click it and choose **Open**, or go to System Settings › Privacy &
   Security › **Open Anyway**.
3. Click through the installer and enter your Mac password when asked.
4. A dialog asks **where to keep your assets**. Keep
   `~/Movies/Edit Deck Library`, or click **Choose Folder…**. If the folder you
   pick already has other files in it, Edit Deck creates an `Edit Deck Library`
   folder inside it.
5. Open Premiere Pro, then go to **Window › Extensions › Edit Deck**.
6. **Dock it.** Drag the Edit Deck tab onto any panel frame. Then use
   **Window › Workspaces › Save as New Workspace** so it's always there.

The installer does three things:

- puts the panel in `/Library/Application Support/Adobe/CEP/extensions/com.editdeck.panel`
- turns on unsigned panels (`PlayerDebugMode`) for CEP 9–14
- creates your library folders and opens them in Finder

## Your library folder

```
Edit Deck Library/
├── Drop Here        ← paste anything; it gets sorted into the folders below
├── Transitions      .mogrt / presets / transition clips
├── Effects          .edpreset / .prfpset
├── Presets          presets you save with ⌘⇧S
├── LUTs             → installed into Lumetri › Creative › Look
├── Fonts            → installed into macOS
├── Titles           .mogrt → also added to Essential Graphics
├── Motion Graphics  .mogrt → also added to Essential Graphics
├── Overlays         light leaks, grain, dust, flares
├── Backgrounds
├── SFX
├── Music
├── Footage
├── Images
├── Projects         reusable .prproj
└── Downloads        files from the Get tab
```

Paste assets into these folders and that's all you need to do. While the panel
is open, Edit Deck:

- unzips `.zip` packs
- sorts whatever is in **Drop Here** into the right folders
- installs LUTs, fonts and templates
- shows everything in the Library tab

You can also drag files straight onto the panel. After adding new fonts or
LUTs, restart Premiere once.

**⚙ › Library folder** has three buttons: **Open**, **Install now** and
**Change…**. Your old `~/Files/Video Editing/Assets` folder stays in the
Library too. You can add more folders from **Library › ⚙ › Add folder**.

> Premiere `.prfpset` presets can't be imported by a panel. Import them from
> the Effects panel's ≡ menu › **Import Presets**.

## Optional tools

```bash
brew install ffmpeg yt-dlp
```

Only download content you own or have permission to use.

## Install by hand (no installer)

```bash
for v in 9 10 11 12 13 14; do defaults write com.adobe.CSXS.$v PlayerDebugMode 1; done
mkdir -p ~/Library/Application\ Support/Adobe/CEP/extensions
cp -R EditDeck ~/Library/Application\ Support/Adobe/CEP/extensions/com.editdeck.panel
```

When you install by hand, the panel asks for your library folder the first
time it opens.

## Updating

Run the new installer. Your library folder and settings are kept. If you
installed by hand, replace the `com.editdeck.panel` folder and restart
Premiere.

## Uninstalling

Double-click **Uninstall Edit Deck.command** in the disk image, or run:

```bash
sudo rm -rf "/Library/Application Support/Adobe/CEP/extensions/com.editdeck.panel"
rm -rf ~/Library/Application\ Support/Adobe/CEP/extensions/com.editdeck.panel
```

Uninstalling doesn't touch your library folder, assets, presets or downloads.

## Troubleshooting

| Problem | Fix |
|---|---|
| Edit Deck missing from Window › Extensions | Run the installer again, then restart Premiere. |
| "Can't be opened because it is from an unidentified developer" | Right-click the .pkg and choose **Open**, or use System Settings › Privacy & Security › Open Anyway. |
| Panel opens blank | Close and reopen it. If it's still blank, open `http://localhost:8099` in Chrome while the panel is open to see the errors. |
| A pasted asset didn't show up | ⚙ › Library folder › **Install now**. Files that Edit Deck doesn't recognise stay in Drop Here. |
| New fonts or LUTs missing in Premiere | Restart Premiere. It reads fonts and LUTs only at launch. |
| "Open a sequence first." | Click into a sequence in the Timeline. |
| "Select one or more clips…" | Select clips in the Timeline before you use the action. |
| A video won't preview | Some codecs (ProRes, HEVC in MOV) can't play in the panel. They still add to the timeline fine. |
| Get tab says yt-dlp isn't installed | Run `brew install yt-dlp`, then press **Check** again. |
