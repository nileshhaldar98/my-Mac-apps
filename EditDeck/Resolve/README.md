# Edit Deck for DaVinci Resolve

> ⚠️ **Version 0.2.0 is untested** (Mac and Windows). It was written without Resolve on the build Mac. Try it on a throwaway folder first, and report anything that doesn't work.

The same folder system as Edit Deck for Premiere: **one folder = one Resolve project**.

```
Bin/
└── Nilesh Gym Edit/          → Resolve project "Nilesh Gym Edit"
    ├── 01 Footage/           → Media Pool bin (subfolders become sub-bins)
    ├── 02 B-Roll/            → bin
    ├── 03 Music/             → bin
    ├── 04 SFX/               → bin
    ├── 05 Voice Over/        → bin
    ├── 06 Assets/            → bin
    ├── 07 Timelines/         → bin with 01 Rough Cut · 02 Edit · 03 Export
    ├── 08 Exports/           (not imported)
    ├── _Cache/               cache, proxies, optimized media, stills
    └── Nilesh Gym Edit.drp   (after "Save .drp": a backup of the Resolve project)
```

## Install

**Mac:** open **Edit Deck for Resolve.dmg** → double-click **Install.command**. If macOS blocks it, right-click → Open.

**Windows:** unzip **Edit Deck for Resolve (Windows).zip** → double-click **Install.cmd**. It copies the script to `%APPDATA%\Blackmagic Design\DaVinci Resolve\Support\Fusion\Scripts\Utility`.

Then open DaVinci Resolve → **Workspace › Scripts › Edit Deck**.

Works in **DaVinci Resolve 18 or newer, free or Studio**. It's a Lua script, so nothing else needs installing.

## Use

| Button | What it does |
|---|---|
| **Create project** | Type a name, pick *On this Mac* / *On external drive*. Edit Deck makes the folder and its subfolders, creates the Resolve project, makes a bin per folder, imports what's there, and makes the timelines to match the footage. |
| **Set up / Open** | In the list, folders show **new — Set up** or **ready — Open**. Double-click works too. |
| **Sync bins** | Imports new files from the open project's folder into the matching bins, adds missing layout folders, sorts loose files (video → Footage, audio → Music, images → Assets), and makes the timelines once footage exists. |
| **Save .drp** | Exports the Resolve project into its folder. Resolve keeps projects in its database, so this is how the folder carries the project with it. |
| **Open Bin folder** | Opens the selected project folder, or the Bin, in Finder. |
| **Settings** | Bin on this Mac, external drive (**Use Bin on this drive** creates `/Volumes/<drive>/Bin`), folder names, timeline names, size and frame rate. |

**Default Bin:** `<your Deck library>/Bin`, the same one the Premiere panel uses (read from `~/Library/Application Support/Edit Deck/config.json`). If there's no Deck library, it's `~/Movies/Edit Deck Projects`. Settings are saved in `~/Library/Application Support/Edit Deck/resolve.conf` (Mac) or `%APPDATA%\Edit Deck\resolve.conf` (Windows). On Windows the default Bin is `Videos\Edit Deck Projects`, and an external drive is any drive letter other than C:.

## What's different from Premiere

- **Resolve projects live in Resolve's database, not in the folder.** Deleting the folder removes the media, cache and `.drp` backup, but the project stays in Resolve's Project Manager until you delete it there.
- Edit Deck points the cache, proxy, optimized media, stills and capture folders to `_Cache`. Resolve versions name these settings differently, so the status line says how many were set. Check **Project Settings › Master Settings › Working Folders** the first time.
- The project name must be unique in Resolve's Project Manager.

## External drive

Settings → tick **Use an external drive too** → pick the drive → **Use Bin on this drive**. When the drive is unplugged, its projects show as "not connected". Keep the drive's name the same.

## Build

```bash
./build.sh          # → dist/Edit Deck for Resolve.dmg and releases/
./build-windows.sh  # → dist/Edit Deck for Resolve (Windows).zip
./build.sh 0.2.0    # new version
```
Releases (Mac DMG + Windows zip) are published automatically by `.github/workflows/editdeck-resolve-release.yml` (tag `editdeck-resolve-vX.Y.Z`).
