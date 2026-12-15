# EditMouse: changelog

Add a section for each new version (`## X.Y.Z`), bump `VERSION`, and push to main. GitHub Actions builds the app and publishes the release.

## 1.0.1
- Fixed: the window was empty on a fresh install (the permission banner stopped the whole window from drawing), so EditMouse could never be given access. Permission now has its own **Allow Access** page.
- Fixed: Settings didn't reopen from the menu bar or when opening the app again.
- Native Mac look: System Settings–style sidebar with coloured icons and each editor's real app icon, grouped forms, a new app icon.
- Menu bar: Allow Access shortcut, per-profile on/off, current app and profile.
- macOS's own "allow access" prompt appears on first launch.

## 1.0.0
- First release: turn extra mouse buttons, scrolls and drag gestures into keyboard shortcuts, macros, text, scripts or app launches.
- Per-app profiles that switch automatically, with Global as the fallback.
- Starter presets for Premiere Pro, After Effects, DaVinci Resolve and Final Cut Pro (default shortcuts).
- Live Test panel, button detection, shortcut recorder, JSON import/export, launch at login.
- Unsigned (ad-hoc): the first time, right-click the app → Open, then allow it under Privacy & Security › Accessibility.
