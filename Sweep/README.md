# Sweep 2.0: storage manager & cleaner for macOS (native SwiftUI)

## Install (no Xcode needed, macOS 14 or newer)

1. Double-click `Sweep.zip` in Downloads to unzip it.
2. In Terminal run:
   ```
   bash ~/Downloads/Sweep/build.sh
   ```
   It compiles with Apple's free command-line Swift compiler, installs **/Applications/Sweep.app** (replacing the old one) and opens it.
3. Recommended: System Settings → Privacy & Security → **Full Disk Access** → turn on **Sweep**. Without it macOS hides the Trash, Mail, app containers and backups.

## What's inside

**Overview dashboard**
- Donut chart of your Mac's disk: junk found, other used space, free.
- Stat tiles: used, free, junk found, selected, devices connected, file count.
- Every connected device with a capacity bar (click one to open it).
- Bar chart of junk by category.
- Home folder analytics: space by file type (donut), by last change (columns), biggest folders (bars) and biggest files (with Show in Finder and Move to Trash).

**Drives & safe eject** (top of the Overview, and in the menu bar)
- Every connected drive with a tick box. Tick the ones you want, then **Eject Selected**, or use **Eject All** for every external drive.
- The **⏏ icon in the menu bar** shows the same list with tick boxes, Eject Selected and Eject All, even when the Sweep window is closed. ⌥⌘E also ejects all drives.
- Ejecting is always safe: macOS finishes any pending writes first, and if a file or app is still using a drive it won't force it. Sweep tells you which drive is busy instead.
- **Unmount** (per drive, Unmount Selected, Unmount All, ⌥⌘U) takes a drive offline but leaves it connected. It then shows under **Not mounted**, where **Mount** or **Mount All** (⌥⌘M) brings it back without unplugging.
- This Mac's own disk can't be ticked, ejected or unmounted.

**Devices** (every mounted drive: this Mac, external disks, USB sticks, SD cards, network shares)
- Updates automatically when you plug in or eject a drive.
- **Files** tab: a Finder-style browser with breadcrumbs. Folder sizes are worked out automatically and shown with size bars. A chart shows what's taking space in the current folder. Sort by size, name or date. Hidden files can be shown. Double-click to open, right-click for Show in Finder, Copy Path or Move to Trash. Tick items to remove several at once.
- **Analytics** tab: the same charts as the dashboard, for the whole drive.
- **Eject** button for external drives.

**Clean Up**: caches, logs, temp files, developer junk, app leftovers, installers, large files, iPhone and iPad files, Trash. Every item shows its full path, size and age. Items under 1 MB are hidden unless you tick the box to show them.

**Advanced tools**
- **Duplicate Finder**: pick any folder or drive. Files are compared by content (SHA-256), not by name. The oldest copy in each set is always kept, and a chart shows where the most space is wasted.
- **Apps & Uninstaller**: every app with its size, version and when it was last opened, plus a chart of the biggest apps. Uninstalling moves the app *and* its caches, preferences, containers and support files to the Trash. Apple apps are protected.

Everything you remove goes through one confirmation sheet that lists each item. Items go to the Trash by default, and you can tick **Delete permanently** to free the space at once.

Shortcuts: ⌘R scans for junk, ⌘⌫ cleans the selected junk, ⌘1 opens the Overview.
