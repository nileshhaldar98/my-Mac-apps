# Apple Battery Hub: Feasibility & Architecture

This document covers the six items requested before coding: feasibility, architecture,
what can be fully built, Apple's limits, the sync strategy and the roadmap.

---

## 1. Feasibility at a glance

| Feature | Status | How |
|---|---|---|
| MacBook battery %, charging, Low Power Mode | ✅ Full, event-driven | IOKit `IOPSCopyPowerSourcesInfo` + `IOPSNotificationCreateRunLoopSource` |
| iPhone / iPad battery %, charging, Low Power Mode | ✅ When our code runs | `UIDevice.batteryLevel/batteryState` |
| Mac ⇄ iPhone two-way sync, same Apple ID | ✅ Full | iCloud Drive folder (free) or CloudKit (paid team) |
| iOS Home Screen widgets (S / M / L) | ✅ Full | WidgetKit |
| iOS Lock Screen widgets (circular / rectangular / inline) | ✅ Full | WidgetKit accessory families |
| macOS desktop / Notification Center widgets | ✅ Full | WidgetKit, same SwiftUI views as iOS |
| Same look on Mac and iPhone | ✅ Full | One shared view set in `BatteryHubKit` |
| Shortcuts actions (4) | ✅ Full | App Intents + `AppShortcutsProvider` |
| iPhone automations: battery level, charger on/off | ✅ Full | Shortcuts personal automations call **Update iPhone Battery** |
| Mac menu bar app, tiny footprint | ✅ Full | `MenuBarExtra`, `LSUIElement`, no polling for own battery |
| AirPods battery, **on Mac** | 🟡 Partial | Only while connected **to the Mac** (`system_profiler` JSON) |
| Magic Keyboard / Mouse / Trackpad | ✅ When connected | IOKit registry `BatteryPercent` |
| AirPods battery, **on iPhone** | ❌ Not possible | No public API. Apple's own Batteries widget uses private system access |
| Apple Watch battery | ❌ Not in v1 | Needs a watchOS companion app (see roadmap) |
| iPad | ✅ Full | Install the same iOS app on the iPad; it publishes itself |
| Real-time iPhone battery on the Mac | ❌ Not possible | iOS has no continuous background monitoring. We show the age instead |

**Bottom line:** everything you asked for can be built except continuous iPhone
monitoring, AirPods-from-iPhone and (for now) Apple Watch. The design works around those
gaps and never shows old data as if it were live.

---

## 2. Architecture

```
┌──────────────────── iPhone / iPad ────────────────────┐        ┌──────────────────────── Mac ─────────────────────────┐
│ BatteryHub-iOS (SwiftUI)                              │        │ BatteryHub-macOS (MenuBarExtra, LSUIElement)         │
│  • UIDevice battery reader (LocalCollector)           │        │  • IOKit power source observer (event-driven)        │
│  • App Intents ◀── Shortcuts automations              │        │  • IOKit HID + system_profiler for accessories       │
│  • BGAppRefresh (opportunistic)                       │        │  • Bluetooth connect/disconnect monitor              │
│            │                                          │        │  • iCloud folder watcher (kqueue) + 5-min safety pull│
│            ▼                                          │        │            │                                         │
│   BatteryHubKit.SyncCoordinator ──publish/fetch──┐    │        │   ┌──publish/fetch── BatteryHubKit.SyncCoordinator   │
│            │                                     │    │        │   │                         │                        │
│            ▼                                     │    │        │   │                         ▼                        │
│   App Group cache (Snapshots/*.json)             │    │        │   │          App Group cache (Snapshots/*.json)      │
│            │ reloadAllTimelines()                │    │        │   │                         │ reloadAllTimelines()   │
│            ▼                                     │    │        │   │                         ▼                        │
│ BatteryHubWidgets-iOS  (same views as Mac)       │    │        │   │          BatteryHubWidgets-macOS (same views)    │
└──────────────────────────────────────────────────│────┘        └───│──────────────────────────────────────────────────┘
                                                   ▼                 ▼
                                  ┌──────────────────────────────────────────────┐
                                  │  iCloud Drive › Battery Hub/                 │  (free)
                                  │    mac-<uuid>.json   ios-<uuid>.json  …      │
                                  │  — or — CloudKit private DB, zone BatteryHub │  (paid team)
                                  └──────────────────────────────────────────────┘
```

### Targets

| Target | Role |
|---|---|
| `BatteryHubKit-iOS` / `BatteryHubKit-macOS` | **Shared sync + data models + widget views** (one source folder, two framework builds) |
| `BatteryHub-iOS` | iPhone/iPad app: dashboard, settings, App Intents, background refresh |
| `BatteryHubWidgets-iOS` | Home Screen + Lock Screen widgets |
| `BatteryHub-macOS` | Menu bar app: Mac battery, accessories, sync, App Intents |
| `BatteryHubWidgets-macOS` | Desktop / Notification Center widgets (compact = small/medium, expanded = large) |

### Data model

* `DeviceBattery`: one reading. `level` is **optional**: `nil` means "Unavailable" and is never replaced by a guess.
  Every reading carries `updatedAt` (when it was *measured*) and `reportedBy`.
* `ReporterSnapshot`: everything one device knows first-hand. **Each device writes only its
  own snapshot file/record**, so devices can never overwrite each other and there are no merge conflicts.
* Merging: union of all snapshots; if two reporters ever describe the same device, the newest reading wins.

---

## 3. What is fully implemented

* MacBook battery, charging, "on adapter but not charging" (optimised charging / charge limit), Low Power Mode.
* iPhone/iPad battery, charging, Low Power Mode, user-chosen device name (iOS hides the real name).
* Two-way sync with throttling: changed values upload immediately; unchanged values at most every 10 min.
* Dashboards on both platforms, light and dark mode, "Updated 4 min ago" on every row.
* Widgets: Small (2 devices), Medium (4), Large (all, up to 6 rows + summary rings), Lock Screen circular /
  rectangular / inline (iOS). Each widget timeline re-renders the ages every 5 min for an hour at no extra budget.
* App Intents: **Update iPhone Battery**, **Update MacBook Battery**, **Refresh All Devices**,
  **Show All Device Batteries** (with a snippet view). All run without opening the app.
* AirPods (L/R/case) and other headphones while connected to the Mac; Magic accessories via IOKit.
  Previously-seen headphones that are disconnected show as **Unavailable · Not connected to Mac**.

---

## 4. Apple's platform limits (and how the design handles them)

| Limit | Design response |
|---|---|
| iOS has no continuous background battery monitoring | iPhone publishes when: the app is open (plus live battery notifications), a **Shortcuts automation** runs, or iOS grants a **BGAppRefresh**. Each reading is timestamped |
| Shortcuts can trigger on Battery Level and Charger and run without asking (iOS 17+) | README shows how to set up 80/50/20% + charger on/off automations, which gives regular updates without draining battery |
| Widgets have a refresh budget | Widgets never fetch. Apps push data and call `reloadAllTimelines()`; the timeline only re-renders ages |
| iCloud Drive / CloudKit are not instant | Typical delay is seconds to a couple of minutes. The UI says "Synced 10:42" and shows each device's age |
| No public AirPods API on iOS; on Mac only while connected | AirPods come from the Mac. When unknown they show "Unavailable", never an old number presented as current |
| CloudKit needs the iCloud capability, which free Personal Teams don't get | Default sync is **iCloud Drive**, which works with a free Apple ID. CloudKit is a switch for paid accounts |
| Free-account iOS builds expire after 7 days | Re-run from Xcode weekly, or use a paid account. The Mac app doesn't expire |
| Mac App Store sandbox blocks `system_profiler` and the iCloud folder | Menu bar app is unsandboxed (personal use / Developer ID). The widget extension is sandboxed |

**Readings are never presented as live.** Ages over 30 min are dimmed and shown in orange.

---

## 5. Synchronisation strategy

**Default: iCloud Drive folder (free, serverless, Apple-supported)**

1. The Mac app creates `iCloud Drive/Battery Hub/` and writes `mac-<uuid>.json` (coordinated, atomic).
2. On iPhone, you pick that folder once in the Files picker. The app stores a **security-scoped bookmark**
   in the App Group, so App Intents and background refreshes can reuse it.
3. Each device writes only its own file and reads all the others. `NSFileCoordinator` triggers downloads of
   files that aren't local yet.
4. Mac side: a kqueue `DispatchSource` on the folder reacts when iCloud delivers the iPhone's new file
   (3 s debounce), and a 5-minute timer is a safety net. iPhone side: pulls on open, every minute while open,
   on every automation/intent and on background refresh.

**Optional: CloudKit (paid Apple Developer Program)**

* Private database, custom zone `BatteryHub`, one `BatterySnapshot` record per reporter (`recordName = reporterID`).
* Fetches use zone changes, so no queryable indexes are needed in the CloudKit schema.
* Same `SyncBackend` protocol, so you switch with a picker. No other code changes.

**Upload rules:** charging state change → immediate. Level change → coalesced (30 s on Mac).
Nothing changed → heartbeat at most every 10 min. All uploads are tiny JSON (~1 KB).

---

## 6. Roadmap

| Phase | Work | Status |
|---|---|---|
| 1 | Shared models, store, iCloud Drive + CloudKit backends, native-style views | ✅ In this repo |
| 2 | iOS app, Home + Lock Screen widgets, App Intents, background refresh | ✅ In this repo |
| 3 | Mac menu bar app, IOKit + Bluetooth accessories, Mac widgets | ✅ In this repo |
| 4 | Build on your Mac, fix any SDK-specific compile issues, test on real devices | ⏭ Next (see README) |
| 5 | Configurable widget (choose which device a Lock Screen ring shows) via `AppIntentConfiguration` | Planned |
| 6 | watchOS companion: `WKInterfaceDevice` battery → `WatchConnectivity` → iPhone publishes it | Planned |
| 7 | CloudKit silent-push subscription so the Mac/iPhone update the moment the other publishes | Planned (paid only) |
| 8 | Low-battery notifications ("MacBook at 15%") on the other device | Planned |
| 9 | Control Center control (iOS 18 / macOS 26) "Refresh batteries" | Planned |
