# Apple Battery Hub

Battery levels for your MacBook, iPhone, iPad, AirPods and Magic accessories, shown in the
same native-style widgets on **both** your iPhone and your Mac.

* iOS 17+ app with Home Screen and Lock Screen widgets
* macOS 14+ menu bar app with desktop widgets
* Swift + SwiftUI + WidgetKit + App Intents. No third-party runtime code, no servers, no private APIs
* Free sync through iCloud Drive (works with a free Apple ID). CloudKit is optional

See **[ARCHITECTURE.md](ARCHITECTURE.md)** for feasibility, platform limits and the sync design.

---

## 1. Build

Requirements: Xcode 15 or newer (Xcode 26 recommended), signed in with your Apple ID
(Xcode › Settings › Accounts). A free Apple ID is enough.

```bash
cd AppleBatteryHub
./setup.sh
```

`setup.sh` installs [XcodeGen](https://github.com/yonaskolb/XcodeGen) via Homebrew if missing (build-time only),
asks for your Team ID (auto-detected from your Apple Development certificate), writes
`Config/Local.xcconfig`, generates `AppleBatteryHub.xcodeproj` and opens it.

Then in Xcode:

1. Scheme **BatteryHub-macOS** › My Mac › Run. A battery icon appears in the menu bar.
   Allow Bluetooth access when asked (needed for AirPods / keyboard levels).
2. Plug in your iPhone, scheme **BatteryHub-iOS** › your iPhone › Run.
   With a free Apple ID: on the iPhone go to Settings › General › VPN & Device Management and trust your developer certificate.

If you change `project.yml`, run `xcodegen generate` again.

## 2. Connect iPhone and Mac (free iCloud Drive sync)

1. Make sure **iCloud Drive** is on for both devices (same Apple ID).
2. Run the Mac app once. It creates **iCloud Drive › Battery Hub**.
3. On iPhone open Battery Hub › **Set Up Sync** › **Choose “Battery Hub” Folder…** › iCloud Drive › Battery Hub › **Open**.
4. Pull to refresh. Your MacBook appears on the iPhone, and your iPhone appears in the Mac menu bar within a minute or two.

## 3. Add the widgets

* **iPhone Home Screen:** long-press › Edit › Add Widget › Battery Hub › Small / Medium / Large.
* **iPhone Lock Screen:** long-press the Lock Screen › Customize › Lock Screen › add Battery Hub (circular, rectangular, inline).
* **Mac:** right-click the desktop › Edit Widgets › Battery Hub › Small / Medium (compact) or Large (expanded).

Order: on iPhone the **MacBook comes first**; on the Mac the **iPhone comes first**; then this device,
AirPods, Watch, iPad, accessories.

## 4. Shortcuts & automations (keeps the Mac up to date)

iOS doesn't let apps watch the battery in the background, so let Shortcuts wake Battery Hub:

1. **Shortcuts › Automation › + › Battery Level** › *Falls Below 80%* › **Run Immediately** ›
   add action **Update iPhone Battery** (Battery Hub).
2. Repeat for 60%, 40%, 20% (and *Rises Above* if you like).
3. **Charger › Is Connected** › Run Immediately › Update iPhone Battery.
4. **Charger › Is Disconnected** › Run Immediately › Update iPhone Battery.

Available actions on both platforms:

| Action | iPhone | Mac |
|---|---|---|
| Update iPhone Battery | Measures and publishes the iPhone | Fetches the latest iPhone reading |
| Update MacBook Battery | Fetches the latest MacBook reading | Measures and publishes the MacBook |
| Refresh All Devices | Measures this device, uploads, downloads others, reloads widgets | Same |
| Show All Device Batteries | Spoken/text list + snippet with ages | Same |

The Update actions return the percentage as a number (`-1` = unavailable), so you can build
your own automations, for example "If MacBook < 20%, send me a notification".
On macOS 26 Tahoe you can also use Mac automations (Battery Level / Charger), although the
menu bar app already reacts to every Mac power change by itself.

## 5. What's real-time and what isn't

| Device | Updated when |
|---|---|
| MacBook | Every battery change (IOKit notification) → uploaded within ~30 s |
| iPhone / iPad | App open (live), a Shortcuts automation, an intent, or a background refresh |
| AirPods / headphones | Only while connected **to the Mac**; otherwise "Unavailable · Not connected to Mac" |
| Magic Keyboard / Mouse / Trackpad | While connected to the Mac |
| Apple Watch | Not yet (needs a watchOS app, see roadmap) |

Every value shows its age ("4m", "Updated 10:42"). Values older than 30 minutes are dimmed.

## 6. Turning on CloudKit (optional, paid Apple Developer Program)

1. In `Config/Local.xcconfig` add `BH_CLOUDKIT_ENABLED = YES`.
2. In `project.yml`, add to **both app targets'** `entitlements.properties`:
   ```yaml
   com.apple.developer.icloud-container-identifiers:
     - $(BH_CLOUDKIT_CONTAINER)
   com.apple.developer.icloud-services:
     - CloudKit
   ```
   and for the iOS app also `aps-environment: development`.
3. `xcodegen generate`, then in each app pick **Sync › CloudKit**.

## 7. Troubleshooting

* **"Choose the Battery Hub folder"**: you're in iCloud Drive mode without a folder picked on iPhone (step 2.3).
* **Mac shows no AirPods**: they must be connected to the Mac (not just the iPhone), and Bluetooth access must be allowed in
  System Settings › Privacy & Security › Bluetooth.
* **Widgets show "Open Battery Hub to start syncing"**: run the app once. Check that the App Group was created
  (Signing & Capabilities shows `group.<prefix>.batteryhub` on iOS).
* **iPhone app stops launching after a week**: free-account apps expire after 7 days. Run it from Xcode again.

## Project layout

```
Shared/BatteryHubKit/   models, App Group store, sync backends, shared SwiftUI widget views
Shared/Widgets/         WidgetKit entry/provider/bundle, compiled into BOTH widget extensions
Shared/AppIntents/      the four Shortcuts actions, compiled into BOTH apps
iOS/App/                iPhone/iPad app
macOS/App/              menu bar app (IOKit, Bluetooth, folder watcher)
Config/                 xcconfig (bundle prefix, team, App Groups, CloudKit flag)
project.yml             XcodeGen spec → AppleBatteryHub.xcodeproj
```
