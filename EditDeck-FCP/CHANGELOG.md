# Edit Deck for Final Cut Pro: changelog

## 0.1.0
⚠️ **Untested**: built without Final Cut Pro on the build Mac. Try it on a throwaway folder first.
- One folder = one Final Cut library (`<name>.fcpbundle` inside the folder). Subfolders become keyword collections, footage is imported in place, and 01 Rough Cut · 02 Edit · 03 Export projects are matched to the footage (via ffprobe).
- Default layout: 01 Footage · 02 B-Roll · 03 Music · 04 SFX · 05 Voice Over · 06 Assets · 07 Exports · _Cache.
- **Sync** imports only new files. Loose files are sorted by type.
- Render files and cache stay inside the library, so deleting the folder deletes everything.
- External drive Bin (**Use Bin on an external drive**). The Bin is shared with Edit Deck for Premiere.
