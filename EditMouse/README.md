# EditMouse

A small macOS menu-bar app that turns extra mouse buttons, scrolls and drag gestures into keyboard shortcuts, with a separate profile for each app. It's built for video editing in Premiere Pro, After Effects, DaVinci Resolve and Final Cut Pro, and works with any mouse.

## Download

Get the latest DMG from the repo's **Releases** page (tag `editmouse-v…`), open it and drag EditMouse to Applications. It's ad-hoc signed, so the first time you open it, right-click the app and choose **Open**.

## Build and install from source

You need macOS 14 or later and Swift (Xcode, or just the Command Line Tools).

```bash
bash build.sh
```

This runs the logic checks, builds `build/EditMouse.app`, installs it into `/Applications` and opens it. Use `BUILD_ONLY=1 bash build.sh` to only build. You can also open `Package.swift` in Xcode and run the `EditMouse` scheme.

To run only the logic checks (matcher and settings file):

```bash
swift run EditMouseChecks
```

## Release a new version

Bump `VERSION`, add a `## X.Y.Z` section to `CHANGELOG.md`, and push to `main`. `.github/workflows/editmouse-release.yml` then builds the DMG and publishes the release.

## First launch: Accessibility permission

EditMouse reads mouse input and sends keystrokes, so macOS asks you to approve it:

1. Open EditMouse. The mouse icon appears in the menu bar.
2. Choose **Settings…** and click **Ask for Permission** in the orange banner.
3. In **System Settings › Privacy & Security › Accessibility**, turn EditMouse on.

Capture starts within a couple of seconds, with no restart needed.

> After a **rebuild**, macOS treats the new build as a different app. If mappings stop firing, remove EditMouse from the Accessibility list with the **–** button and add it again.

## Using it

- **Live Test** (sidebar) shows what your mouse sends: button numbers, scroll directions, gestures, and which mapping fired. Start here to learn your mouse's button numbers.
- **Profiles**: **Global** applies everywhere. An app profile becomes active when that app is in front, and it wins over Global. Anything the app profile doesn't map falls back to Global.
- **Add App Profile** (bottom of the sidebar) takes a running app, any app from `/Applications`, or an editor preset.
- **Add a mapping**: open a profile and click **+**.
  - *When I…*: a mouse button (click, double click or long press), a scroll (optionally while holding a button), or a gesture (hold a button and drag). Any of these can be combined with ⌃ ⌥ ⇧ ⌘ fn. Use **Detect** to pick a button by pressing it.
  - *…do this*: a recorded keyboard shortcut, a sequence of shortcuts with delays, a built-in action, typed text, opening an app, file or URL, a shell script, AppleScript, or pass-through.
- Mappings can be reordered by dragging, switched off with their toggle, searched, duplicated and deleted (right-click).
- **General** holds the timing settings (long press, double click, gesture distance, scroll speed, key press length), launch at login, and import, export and reset.

Left and right clicks are never intercepted. A button with nothing mapped is left completely alone. A button that has only a long-press or gesture mapping still clicks normally on a short press.

## Starter presets

Each editor gets the same layout. All of them assume the app's **default** keyboard shortcuts.

| Trigger | Premiere Pro | After Effects | DaVinci Resolve | Final Cut Pro |
|---|---|---|---|---|
| Button 4 | Undo | Undo | Undo | Undo |
| Button 5 | Redo | Redo | Redo | Redo |
| Long-press Button 4 | Add Edit ⌘K | Split Layer ⇧⌘D | Split Clip ⌘\ | Blade ⌘B |
| Middle click | Play/Pause | Play/Pause | Play/Pause | Play/Pause |
| Hold Button 5 + scroll | Zoom timeline = / - | Zoom = / - | Zoom ⌘= / ⌘- | Zoom ⌘= / ⌘- |
| Hold middle + drag ← / → | Prev/next edit ↑ / ↓ | Prev/next keyframe J / K | Prev/next edit ↑ / ↓ | Prev/next edit ↑ / ↓ |

## Settings file

Settings are stored in `~/Library/Application Support/EditMouse/config.json`. The JSON is versioned, so newer app versions can still load older files. **Export** and **Import** in General copy the same file, for backups or for moving to another Mac.

## Not in v1

Trackpad gestures (macOS has no public API for them), keyboard-only triggers, App Store sandboxing and iCloud sync.
