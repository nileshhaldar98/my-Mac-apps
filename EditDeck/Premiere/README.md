# Edit Deck

A dockable panel for **Adobe Premiere Pro on macOS and Windows** (Windows build untested) that makes everyday editing faster:
one-click edit tools, auto captions with 320+ styles, styled text (titles, pills, product cards), 91 Deck FX effects, an asset
library that installs itself, a link downloader, and folder-based projects.

- **Version:** see `CSXS/manifest.xml` (current: 1.9.0) · what changed: [CHANGELOG.md](CHANGELOG.md)
- **Download:** the latest DMG is on the repo's **Releases** page (built automatically, see [Releases](#releases-automatic)). Every version you build on this Mac is also kept in `releases/`.
- **Install details & troubleshooting:** [INSTALL.md](INSTALL.md) (Mac) · [INSTALL-Windows.md](INSTALL-Windows.md) (Windows)

---

## Contents

1. [Install](#install)
2. [Using Edit Deck](#using-edit-deck): every tab
3. [Projects: one folder = one project](#projects-one-folder--one-project)
4. [External drive](#external-drive)
5. [Requirements](#requirements)
6. [Building it yourself](#building-it-yourself)
7. [Releases (automatic)](#releases-automatic)
8. [Folder structure](#folder-structure)
9. [How it works (for developers)](#how-it-works-for-developers)
10. [Troubleshooting](#troubleshooting)

---

## Install

1. Quit Premiere Pro.
2. Open **Edit Deck.dmg** → double-click **Edit Deck Installer.pkg**.
   It isn't notarised, so the first time: right-click → **Open**, or System Settings › Privacy & Security › **Open Anyway**.
3. Enter your Mac password when asked.
4. Choose where your **asset library** lives (default `~/Movies/Edit Deck Library`).
5. Open Premiere → **Window › Extensions › Edit Deck**. Dock it, then **Window › Workspaces › Save as New Workspace**.

**Updating:** run the new installer, then **restart Premiere** (an open panel keeps showing the old version until then). Settings and library are kept.

**Uninstalling:** double-click **Uninstall Edit Deck.command** in the DMG. Your library, assets and projects are not touched.

---

## Using Edit Deck

The panel has seven tabs. A second panel, **Edit Deck Browser** (Window › Extensions), is a Finder-style file browser you can dock next to the Project panel. Every button shows its result in the status bar at the bottom.
**⌘K** opens Quick search for any action, sound, effect or preset.

### Edit
| Card | What it does |
|---|---|
| Speed ramp | Time-remap speed ramps on the selected clip (nests it first so it always works). |
| Cut at playhead | Razor all / selected tracks at the playhead. |
| Remove | Ripple delete, remove gaps. |
| Navigate | Jump between edits and markers. |
| Markers | Add named, coloured markers. |
| Clip | Enable/disable, speed, nest, freeze and other one-clicks. |
| Trim & move | Nudge, trim to playhead, ripple trims. |
| Sequence | In/out, duplicate, settings helpers. |
| Fades | Audio and video fades in one click. |
| Edited parts | Highlight / select what's been changed. |
| Beat markers | Detects beats in music and drops markers for cutting on the beat. |

### Captions
1. Select the audio (or nothing for the whole sequence) → **Transcribe**. Runs **on your Mac** with whisper.cpp; the first time it downloads a speech model.
2. Fix any words in the **Captions** card.
3. Pick a **Style** (327 built-in; the **Aesthetic** group has soft serif cards and pills in Teal, Sage, Blush, Sand and Ink) or tick **Select multiple** to mix several styles (in order or shuffled).
4. **Add to timeline:** renders a transparent caption video on the top track, sized and placed for you. Or export **SRT** / native Premiere captions.

Re-editing words and adding again swaps the caption clip in place. Captions are saved in the project's `_Cache/Captions` for Edit Deck projects, otherwise in `~/Movies/Edit Deck Captions`.

### Text
Styled text for titles, hooks and product names, in the same look as the Aesthetic captions.
1. Pick a style: **Title pill**, **Accent pill**, **Numbered card**, **Label card**, **Serif** or **Tracked caps**, then a colour (Teal, Sage, Blush, Sand, Ink).
2. Type the text (a new line makes two lines). Cards also take a brand line and a number; **+1** steps to the next number.
3. Set size, position, seconds and, if you like, another font. The preview shows a 9:16 frame.
4. **Add at playhead** puts it on the first free video track above what's there.
5. To change one later: select it on the timeline → **Edit selected** → change anything → **Update**. It's redrawn in place, keeping its spot and length.

Text is saved as a PNG plus a settings file in the project's `_Cache/Text` (otherwise `~/Movies/Edit Deck Text`). Fonts used: Playfair Display and Montserrat.

### Effects
Apply any Premiere effect by name, favourites, transitions, quick motion (zoom/punch-ins) and the **Deck FX** pack (91 effects and text animations in 9 folders).

### Library
Everything in your library folder, with previews. Click to add to the timeline. Paste files into the folders (or drop them on the panel): `.zip` packs unzip, LUTs go into Lumetri, fonts into macOS, `.mogrt` into Essential Graphics, and **Drop Here** gets sorted.

### Get
Paste a link to download video or audio (up to 4K) into `Library/Downloads`. Needs `yt-dlp`. **Only download content you own or have permission to use.**

### Organize
| Card | What it does |
|---|---|
| **Projects** | Folder-based projects. See below. |
| Workflow | Create edit sequences (Raw · Rough Cut · Edit · Color · Export) with one set of settings, and GPU proxies made several at a time and attached automatically. |
| Project bins | Create standard bins, auto-sort loose items by type, delete empty bins. |
| Auto labels | Colours clips by role (A-roll, B-roll, SFX, music, voice, graphics…). |
| Label selected clips | Any of Premiere's 16 label colours. |
| Tracks | Lock/unlock, mute/unmute, target/untarget all tracks. |

### ⚙ Settings
Keyboard shortcuts (click, press keys), library folder (Open / Install now / Change), library preview position.

---

## Projects: one folder = one project

Every job is a single folder. Delete the folder and the project, footage, previews, auto-saves, captions and proxies are all gone. Nothing is left behind.

```
Deck/Bin/
└── Nilesh Gym Edit/
    ├── Nilesh Gym Edit.prproj
    ├── 01 Footage/        main camera clips (subfolders like A-Cam become sub-bins)
    ├── 02 B-Roll/         cutaways, extra shots
    ├── 03 Music/          songs, beds
    ├── 04 SFX/            whooshes, hits, risers
    ├── 05 Voice Over/     VO, interview audio
    ├── 06 Assets/         logos, graphics, overlays, titles
    ├── 07 Sequences/      bin for 01 Rough Cut · 02 Edit · 03 Export (folder stays empty)
    ├── 08 Exports/        final renders (not imported)
    └── _Cache/            previews, auto-save, captures, captions, proxies (not imported)
```

Files dropped loose into the project folder still get sorted by type: video goes to **01 Footage**, audio to **03 Music**, images to **06 Assets**. **Set up** and **Sync bins** add any missing layout folders to an existing project.

**New project:** Organize › Projects → type a name → **Create project**. Edit Deck:
1. makes the folder and subfolders,
2. creates `<name>.prproj` inside it (your other open project stays open),
3. points Premiere's previews, auto-save and captures at `_Cache`,
4. makes a bin for every folder and imports what's already there,
5. creates **01 Rough Cut · 02 Edit · 03 Export**, matched to your footage's size and frame rate.

If the folder has no footage yet, the sequences are made the first time you click **Sync bins** after adding some.

**Daily use**
- Drop new files into the folders → **Sync bins** imports only the new ones into the matching bins.
- A folder you made yourself shows **Set up** ("1 new folder found"). Nothing is created until you click it.
- **Open** opens a project from the list; the open one is highlighted.
- Done with a job? Delete its folder.

**Settings (⚙ on the Projects card)**
- Projects folder on this Mac (default `<Deck library>/Bin`, falling back to `~/Movies/Edit Deck Projects`)
- **Use an external drive too** (on/off)
- Folder names, sequence names, sequence size and frame rate ("Match the footage" by default)

> Premiere's **media cache** is one setting shared by all projects, so it can't live in a project folder.
> Turn on Premiere › Settings › Media Cache › *Automatically delete cache files older than 30 days*.

---

## External drive

Projects can live on an external drive too, in a **Bin** folder just like the one in your Deck library.

1. ⚙ on the Projects card → tick **Use an external drive too**.
2. Pick the drive from the **Drive** list → **Use Bin on this drive**. This creates `/Volumes/<drive>/Bin`, or uses it if it already exists.
   Prefer another folder? Click **Choose another folder…**.
3. When creating a project, pick **On this Mac** or **On external drive**.
4. Any folder you drop into the drive's Bin shows **Set up** in the list, the same as in your Deck Bin.

The list updates by itself when you plug the drive in or out.

- Footage plays straight from the drive. Premiere never copies it.
- **Plug the drive in before opening Premiere.**
- **Never rename the drive.** Premiere finds clips by the drive's name (`/Volumes/T7`).
- Don't move or rename folders after you start editing.
- Unplugged? Its projects show **"T7 not connected"** and nothing breaks. Clips show *Media Offline* until you plug it back in and reopen.
- Use an **SSD** for 4K. Slow drive? Make proxies (Organize › Workflow › Create proxies → *Project folder › _Cache › Proxies*).
- Format **APFS** (Mac only) or exFAT (Mac + Windows). Always eject before unplugging.
- One drive = one copy. Back it up until the job is delivered.

---

## Requirements

| What | Why |
|---|---|
| macOS 13+ (Apple silicon or Intel) | |
| Premiere Pro 2022 (v22) or newer | built and tested on 27.0 |
| `ffmpeg` *(optional)* | proxies, caption rendering, LUT previews, MP3 |
| `whisper-cpp` *(optional)* | auto captions |
| `yt-dlp` *(optional)* | Get tab |

```bash
brew install ffmpeg whisper-cpp yt-dlp
```

---

## Building it yourself

Needs Xcode Command Line Tools (`xcode-select --install`).

```bash
cd ~/Developer/my-Mac-apps/EditDeck
./build.sh            # builds the current version
./build.sh 1.6.0      # sets a new version in CSXS/manifest.xml, then builds
```

Output:
- `dist/Edit Deck.dmg` and `dist/Edit Deck Installer.pkg`, the latest build
- `releases/Edit Deck <version>.dmg`, a copy of every version you've built on this Mac

**Quick testing without the installer:** copy the folder to
`~/Library/Application Support/Adobe/CEP/extensions/com.editdeck.panel` (PlayerDebugMode must be on, see INSTALL.md) and reload the panel.

---

## Releases (automatic)

`.github/workflows/editdeck-release.yml` (at the repo root) runs on GitHub's Mac runners whenever something in `EditDeck/Premiere/` is pushed to `main`:

1. runs `./build.sh` (Mac) and `./build-windows.sh` (Windows zip),
2. uploads the DMG, PKG and Windows zip as build artifacts (every push),
3. if the version is **new**, publishes a GitHub Release **"Edit Deck X.Y.Z"** (tag `editdeck-vX.Y.Z`) with the Mac DMG, PKG and Windows zip attached and the matching section of `CHANGELOG.md` as release notes.

**To release a new version:**
```bash
./build.sh 1.6.0                 # bump + build the Mac installer
./build-windows.sh               # build the Windows zip
# add a "## 1.6.0" section at the top of CHANGELOG.md
git add -A && git commit -m "Edit Deck 1.6.0" && git push
```
You can also run it by hand: GitHub → Actions → *Edit Deck release* → **Run workflow**.

---

## Folder structure

```
EditDeck/Premiere/
├── CSXS/manifest.xml        panel id, version, Premiere version range
├── client/                  the panel UI (HTML + JS, runs in CEP with Node)
│   ├── index.html           layout + styles
│   ├── platform.js          Mac / Windows differences (paths, tools, drives)
│   ├── main.js              tabs, status bar, ED.run() bridge to Premiere
│   ├── projects.js          Projects card (folders, external drive, sync)
│   ├── captions.js, capcore.js   transcription, styles, rendering
│   ├── workflow.js          sequences, proxies, auto labels
│   ├── library.js, setup.js     asset library + first-run setup
│   ├── download.js          Get tab
│   ├── speedramp.js, beats.js, guides.js, fastpreview.js, palette.js, settings.js
├── host/index.jsx           ExtendScript that talks to Premiere (all ED.* actions)
├── Deck FX/                 91 effect presets in 9 folders
├── installer/
│   ├── distribution.xml     installer layout (__VERSION__ filled in by build.sh)
│   ├── resources/           welcome + finish pages
│   ├── scripts/postinstall  enables CEP panels, creates the library folders
│   ├── Uninstall Edit Deck.command
│   └── windows/             Install/Uninstall .cmd + PowerShell for Windows
├── docs/                    user guide (PDF + HTML)
├── build.sh                 builds pkg + dmg
├── build-windows.sh         builds the Windows zip
├── INSTALL-Windows.md       Windows install guide
├── releases/                local copies of every build (not in git)
├── dist/                    latest build (not in git)
├── INSTALL.md · CHANGELOG.md · README.md
└── .debug                   CEP remote-debug port 8099
```

---

## How it works (for developers)

- The panel (`client/`) calls Premiere through `ED.run(name, arg)` → `ed_run()` in `host/index.jsx`, which returns `OK|message` or `ERR|message`.
- Node is enabled in the panel, so file work (scanning folders, ffmpeg, whisper) happens in JS; only Premiere work happens in ExtendScript.
- **Projects:** `ED.deckCreate` uses `app.newProject`, then works on that `Project` object directly (`importFiles`, `createNewSequenceFromClips`). It doesn't use QE, because QE keeps pointing at the previously active project. Scratch disks are set with `app.setScratchDiskPath`.
- **Debugging:** with the panel open, visit `http://localhost:8099` in Chrome for DevTools. `location.reload()` in the console reloads the panel.
- Settings live in the panel's `localStorage` (`ed.projects`, `ed.shortcuts`, …) and `~/Library/Application Support/Edit Deck/config.json` (library folder).

---

## Troubleshooting

| Problem | Fix |
|---|---|
| New features missing after updating | Restart Premiere (or close and reopen the panel). |
| Edit Deck missing from Window › Extensions | Run the installer again and restart Premiere. |
| "unidentified developer" | Right-click the .pkg → Open. |
| Projects: "drive isn't connected" | Plug the drive in, then click **Refresh**. Check the drive name hasn't changed. |
| Projects: sequences not created | There was no footage yet. Add some and click **Sync bins**. |
| Clips show *Media Offline* | The drive is unplugged or was renamed, or the folders were moved. |
| Captions button says it needs whisper.cpp | `brew install whisper-cpp` |
| Proxies need ffmpeg | `brew install ffmpeg` |

More in [INSTALL.md](INSTALL.md).
