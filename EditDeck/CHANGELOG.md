# Edit Deck: changelog

Newest first. The section for a version becomes its GitHub Release notes, so keep the `## X.Y.Z` heading format.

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
