# Edit Deck: changelog

Newest first. The section for a version becomes its GitHub Release notes, so keep the `## X.Y.Z` heading format.

## 1.9.0
- **Edit Deck Browser:** a second panel (Window › Extensions › Edit Deck Browser) you can dock anywhere, e.g. on the left like the Project panel. Finder-style list and icon views with video thumbnails, pinned folders in a sidebar (pin button, right-click, or drop a folder on the sidebar), drives, the open project's folder, Space for a quick preview, drag files (several at once) to the timeline or Project panel, double-click to add at the playhead, right-click to import into a bin.
- **Premiere look:** Edit Deck now uses Premiere's own greys with a blue accent (no orange), flat tabs, no animations, and follows Window › Appearance brightness.
- **Timeline format:** one click sets the open sequence to 9:16, 4:5, 1:1, 16:9, 4:3, 3:4, 2:3, 1.91:1, 21:9, 2.39:1, 2:1 or DCI 4K (1080, 720 or 4K), at any frame rate, or a custom size.
- **Adjustment layer:** one click adds one over the selected clips (or In→Out, or 5 s at the playhead) on a free track, sized to the frame.
- **Mono:** tick Mono in Library and sounds go onto the timeline as mono (a mono copy is made once and reused).
- **Get › any link:** YouTube, Instagram, TikTok, X and ~1,800 video sites, Spotify songs (saved as MP3 from the matching YouTube upload), Google Drive and Dropbox shares, and any direct file (PDF, images, zip…).
- **Projects:** folders you drop into a project (clients, shoots) go into 01 Footage; a "B Roll" or "music" folder becomes the matching standard folder; every folder in Bin gets the standard folders automatically; new files sync into bins on their own while the project is open. Previews, auto-saves and proxies stay in Premiere's default places.
- **Text:** 7 more styles in the same card look (Dark card, Tip, Quote, Big number, Lower third, Checklist) and **Caption style**, which draws your text in any of the 327 caption designs.
- **Auto captions:** fixed "Hindi / Hinglish" giving no words with the turbo model; it now writes Hindi speech in Roman letters ("main 9 out of 10 bolungi…").
- **LUTs:** after installing a LUT the status keeps the "restart Premiere once" note (Premiere reads new LUTs only at launch).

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
