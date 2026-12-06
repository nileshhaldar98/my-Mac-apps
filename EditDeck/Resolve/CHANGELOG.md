# Edit Deck for DaVinci Resolve: changelog

## 0.2.0
⚠️ **Untested** on both systems: built without DaVinci Resolve.
- **Windows:** `Edit Deck for Resolve (Windows).zip`. Unzip it and double-click **Install.cmd**. Settings live in `%APPDATA%\Edit Deck`. External drives are drive letters other than the system drive (`E:/Bin`).
- Clip paths are compared the same way on both systems, so Sync doesn't import a file twice on Windows.
- The source moved to `EditDeck/Resolve/` in the repo.

## 0.1.0
⚠️ **Untested**: built without DaVinci Resolve on the build Mac. Try it on a throwaway folder first.
- One folder = one Resolve project. Folders in your Bin show **Set up**. Subfolders become Media Pool bins, footage is imported, and 01 Rough Cut · 02 Edit · 03 Export timelines are made to match the footage.
- Default layout: 01 Footage · 02 B-Roll · 03 Music · 04 SFX · 05 Voice Over · 06 Assets · 07 Timelines · 08 Exports · _Cache.
- **Sync bins**: imports new files, sorts loose files by type, and adds missing layout folders.
- Cache, proxies, optimized media and stills are pointed to `_Cache`.
- **Save .drp** exports the project into its folder.
- External drive Bin (**Use Bin on this drive**). The Bin is shared with Edit Deck for Premiere.
