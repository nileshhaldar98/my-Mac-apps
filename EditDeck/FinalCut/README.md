# Edit Deck for Final Cut Pro

Mac only: Final Cut Pro doesn't run on Windows.

> ⚠️ **Version 0.1.0 is untested.** It was written without Final Cut Pro on the build Mac. Try it on a throwaway folder first, and report anything that doesn't work.

The same folder system as Edit Deck for Premiere: **one folder = one Final Cut library**.

```
Bin/
└── Nilesh Gym Edit/
    ├── Nilesh Gym Edit.fcpbundle   the Final Cut library (render files + cache live inside it)
    ├── 01 Footage/                 → keyword collection "01 Footage" (subfolders become keywords too)
    ├── 02 B-Roll/                  → keyword collection
    ├── 03 Music/                   → keyword collection
    ├── 04 SFX/                     → keyword collection
    ├── 05 Voice Over/              → keyword collection
    ├── 06 Assets/                  → keyword collection
    ├── 07 Exports/                 (not imported)
    └── _Cache/                     import files + what's already imported
```
The library has one event named after the project, with **01 Rough Cut · 02 Edit · 03 Export** projects matched to your footage.

**Deleting the folder deletes everything.** Media is imported in place, not copied, and Final Cut keeps render files and cache inside the library, which is inside the folder.

## Install

1. Open **Edit Deck for Final Cut.dmg** and drag the app to **Applications**.
2. First launch: right-click → **Open**, because the app isn't notarised.
3. Needs **Final Cut Pro 10.6 or newer** and Python 3. macOS offers to install Python with the Command Line Tools the first time if it's missing.
4. Optional but recommended: `brew install ffmpeg`. Edit Deck uses `ffprobe` to read each clip's size, frame rate and length. Without it, it assumes 1920×1080 at 25 fps.

## Use

Open **Edit Deck for Final Cut**. A menu lists your projects:

| Item | What it does |
|---|---|
| **Create new project…** | Type a name and pick *Mac* or *External drive*. Edit Deck makes the folder and subfolders, writes an FCPXML file and opens it in Final Cut, which creates the library, keyword collections and projects. |
| **A folder marked NEW: Set up** | A folder you made yourself in the Bin. Picking it sets it up the same way. |
| **A ready project (Sync / open)** | Imports only the files added since last time, into the same library and event. Also adds missing layout folders and makes the projects once footage exists. |
| **Settings…** | Bin on this Mac, external drive on/off, **Use Bin on an external drive** (creates `/Volumes/<drive>/Bin`), folders, project names, size and frame rate. |
| **Open Bin folder** | Opens the Bin in Finder. |

Loose files at the top of a project folder are sorted by type: video → 01 Footage, audio → 03 Music, images → 06 Assets.

**Default Bin:** `<your Deck library>/Bin`, the same one the Premiere panel uses. If there's no Deck library, it's `~/Movies/Edit Deck Projects`. Settings are saved in `~/Library/Application Support/Edit Deck/fcp.json`.

## Notes

- Final Cut uses **keyword collections** instead of bins. A clip in `01 Footage/A-Cam` gets the keywords "01 Footage" and "A-Cam".
- Final Cut may ask where to put the library, or whether to import into the open library. Choose the project's library.
- External drive: plug it in before opening Final Cut and keep its name the same.

## Build

```bash
./build.sh          # → dist/Edit Deck for Final Cut.dmg and releases/
./build.sh 0.2.0    # new version
```
Releases are published automatically by `.github/workflows/editdeck-fcp-release.yml` (tag `editdeck-fcp-vX.Y.Z`).
