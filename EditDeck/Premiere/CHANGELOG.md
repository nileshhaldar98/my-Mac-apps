# Edit Deck: changelog

Newest first. The section for a version becomes its GitHub Release notes, so keep the `## X.Y.Z` heading format.

## 1.8.1
- **Text › Look:** **Bold** (Poppins, the original reel look: caps title pill, plain number badge, bold names) or **Elegant** (Playfair Display). Bold is the default.
- Text and other overlays no longer land on a hidden video track (eye off).
- Fixed: the Text drawing could fail to load if the panel opened on another tab first.

## 1.8.0
- **Text tab:** styled titles and product names, editable from Edit Deck. Six styles (Title pill, Accent pill, Numbered card, Label card, Serif, Tracked caps) in five colours (Teal, Sage, Blush, Sand, Ink). Add at playhead, then **Edit selected** → **Update** to change the words, colour, size or position in place.
- **Aesthetic captions:** 25 new caption styles (Card, Dark Card, Pill, Serif, Tracked) in the same five colours, using Playfair Display and Montserrat. Find them under the new **Aesthetic** category.

## 1.7.0
- **Windows build (untested):** `Edit Deck for Windows.zip` on the release page. Unzip it and double-click **Install Edit Deck.cmd**. No admin needed. See [INSTALL-Windows.md](INSTALL-Windows.md).
- Paths, tools (ffmpeg, ffprobe, yt-dlp, whisper-cli), external drives (drive letters), unzipping and "open folder" now work on both Mac and Windows through one helper, `client/platform.js`.
- Project paths are compared the same way on both systems (Windows uses backslashes and ignores case).
- The source moved to `EditDeck/Premiere/` in the repo, next to the Resolve and Final Cut versions.

## 1.6.2
- **Bin on an external drive:** ⚙ › Projects › pick the drive and click **Use Bin on this drive**. This creates a `Bin` folder at the top of the drive. New folders in it show **Set up**, the same as the Bin in your Deck library. **Choose another folder…** picks any other folder on the drive.
- The project list updates by itself when a drive is plugged in or out.
- Fixed: on exFAT drives, the empty "Adobe Premiere Pro Audio Previews" folder next to a project wasn't removed because of macOS's hidden `._` files. Sync now cleans it up too.

## 1.6.1
- **New project layout:** 01 Footage · 02 B-Roll · 03 Music · 04 SFX · 05 Voice Over · 06 Assets · 07 Sequences · 08 Exports · _Cache. Each folder becomes a bin. Rough Cut / Edit / Export go into the 07 Sequences bin.
- **Set up** and **Sync bins** add any missing layout folders to existing projects.
- Loose files at the top of a project folder are sorted into bins by type: video → 01 Footage, audio → 03 Music, images → 06 Assets. Files on disk don't move.
- Older projects: Sync moves their sequences into 07 Sequences.
- Removes the empty "Adobe Premiere Pro Audio/Video Previews" folder Premiere creates next to a new project, because previews go to _Cache.

## 1.6.0
- **Bin folder:** your Deck library now has a **Bin** folder, and it's the default home for projects. Each folder inside Bin becomes a Premiere project, and its subfolders become bins.
- The Library tab and the auto-sorter skip Bin, so project footage doesn't mix with your assets.

## 1.5.0
- **Projects:** one folder = one Premiere project. Create a project by name. Subfolders become bins, footage is imported, and 01 Rough Cut · 02 Edit · 03 Export are created to match the footage.
- Previews, auto-saves, captures, captions and proxies go into the project's `_Cache` folder, so deleting the folder removes everything.
- **Sync bins** imports new files into matching bins. Folders you make yourself show **Set up**.
- **External drive** setting (off by default). Projects on a drive that isn't plugged in show as "not connected".
- Proxies can be saved into the project's `_Cache/Proxies`.
- Build script, automatic GitHub releases, full README.

## 1.4.1
- Captions: select several styles and mix them, in order or shuffled.

## 1.4.0
- Auto captions: on-device transcription (whisper.cpp), 302 original styles, transparent caption video placed on the timeline, SRT and native captions, re-edit in place.
- Fixed first words being timed too early when the audio starts with silence.

## 1.3 and earlier
- Edit tools, Deck FX (91 effects), asset library with auto-install, Get tab (downloads up to 4K), Workflow sequences and GPU proxies, project bins, auto labels, markers, beat markers, speed ramp.
