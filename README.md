# my-Mac-apps

Small apps for Mac (and some for Windows), all released automatically by GitHub Actions. Downloads are on the **Releases** page.

| App | Folder | What it is | Version lives in | Release tag |
|---|---|---|---|---|
| **Edit Deck** (Premiere, Resolve, Final Cut) | [`EditDeck/`](EditDeck) | Video-editing panels and scripts | see [EditDeck/README.md](EditDeck/README.md) | `editdeck-v…`, `editdeck-resolve-v…`, `editdeck-fcp-v…` |
| **Battery Hub** | [`AppleBatteryHub/`](AppleBatteryHub) | Battery levels of your Apple devices in the menu bar | `AppleBatteryHub/VERSION` | `batteryhub-v…` |
| **EditMouse** | [`EditMouse/`](EditMouse) | Mouse buttons, scroll and gestures → editing shortcuts, per app (menu bar) | `EditMouse/VERSION` | `editmouse-v…` |
| **CLIPSTACK** | [`CLIPSTACK/`](CLIPSTACK) | Clipboard history (⌘⇧V) | `CLIPSTACK/VERSION` | `clipstack-v…` |
| **Sweep** | [`Sweep/`](Sweep) | Storage manager and cleaner | `Sweep/VERSION` | `sweep-v…` |
| **Thock** | [`thock-main/`](thock-main) | Mechanical keyboard sounds in the menu bar | `thock-main/VERSION` | `thock-v…` |

## Release a new version
1. Change the version (the `VERSION` file, or `build.sh X.Y.Z` for Edit Deck).
2. Add a `## X.Y.Z` section to that app's `CHANGELOG.md`. It becomes the release notes.
3. Commit and push to `main`. The app's workflow in `.github/workflows/` builds it and publishes the release.

Pushing without a new version only rebuilds the app; the result is kept under **Actions › Artifacts**. Any workflow can also be started by hand: **Actions › (app) release › Run workflow**.

The apps are ad-hoc signed, not notarised. First launch: right-click the app → **Open**. The Battery Hub release is built without your Apple team, so its widgets and iCloud sync may not work; install it from Xcode for those. The iPhone app isn't released, because it needs signing.
