# Edit Deck

The same folder-based editing workflow for three editors: **one folder = one project**, with subfolders that become bins.

| App | Folder | Mac | Windows | Release tag |
|---|---|---|---|---|
| **Edit Deck for Premiere Pro**: panel with edit tools, captions, Deck FX, asset library, projects | [`Premiere/`](Premiere) | ✅ DMG / PKG | ⚠️ zip (untested) | `editdeck-vX.Y.Z` |
| **Edit Deck for DaVinci Resolve**: Lua script (Workspace › Scripts) | [`Resolve/`](Resolve) | ⚠️ DMG (untested) | ⚠️ zip (untested) | `editdeck-resolve-vX.Y.Z` |
| **Edit Deck for Final Cut Pro**: app that writes FCPXML | [`FinalCut/`](FinalCut) | ⚠️ DMG (untested) | Final Cut is Mac only | `editdeck-fcp-vX.Y.Z` |

All three share the same **Bin** folder (`<Deck library>/Bin`) and the same project layout:

```
<Project>/
├── 01 Footage   02 B-Roll   03 Music   04 SFX   05 Voice Over   06 Assets
├── 07 Sequences (Premiere) / 07 Timelines (Resolve) / 07 Exports (Final Cut)
├── 08 Exports
└── _Cache       previews, cache, proxies (deleting the folder deletes everything)
```

## Download
Every app is built and released automatically by GitHub Actions. Get the files from the repo's **Releases** page.

## Releasing a new version
| App | Bump the version | Then |
|---|---|---|
| Premiere | `Premiere/build.sh X.Y.Z` (also builds the Mac installer), `Premiere/build-windows.sh` | add `## X.Y.Z` to `Premiere/CHANGELOG.md`, commit, push |
| Resolve | `Resolve/build.sh X.Y.Z`, `Resolve/build-windows.sh` | add `## X.Y.Z` to `Resolve/CHANGELOG.md`, commit, push |
| Final Cut | `FinalCut/build.sh X.Y.Z` | add `## X.Y.Z` to `FinalCut/CHANGELOG.md`, commit, push |

A push only publishes a release when the version is new; otherwise the build is kept as an Actions artifact.
