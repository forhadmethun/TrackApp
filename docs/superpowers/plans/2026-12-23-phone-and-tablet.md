# iPhone and Android Tablet Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Count iPhone time in TrackApp, and show all devices in one mobile app that also tracks an Android tablet and floats a timer there.

**Architecture:** TrackApp on the Mac reads the copy of iPhone usage that macOS keeps, turns it into the existing `DeviceDay`, and syncs it through the existing Notion tables as one more device. The mobile app reads the "TrackApp Days" table. On Android it also writes its own rows there.

**Tech Stack:** Mac: Swift 5.9, SwiftUI, XCTest, no new dependencies. Mobile: Expo SDK 58 or newer, React Native, TypeScript, Jest, Kotlin for the Android module.

**Spec:** `docs/superpowers/specs/2026-12-23-phone-and-tablet-design.md`. Background on sync: `docs/superpowers/specs/2026-12-23-timeline-websites-and-sync-design.md`.

## Global Constraints

- Free: no paid Apple membership, no EAS plan, no server.
- macOS 14 or newer. iOS 16.4 or newer. Android 10 (API 29) or newer.
- The Notion format does not change: other Macs may run the current version. In particular, `AppCategory` stays `coding, communication, browsing, other`.
- Each device's rows have one writer, except iPhone rows, where two Macs must converge (Task 1).
- Saved history never shrinks because macOS or Android deleted its older records.
- The repository is public. Never commit tokens, Apple team IDs, device IDs, names or real usage data. Fixtures are made up.
- One pull request per task. Ask the owner before merging.
- Code comments say why, in one line. Follow the style of the existing code.

## Before starting: steps for the owner

- [x] **iPhone and Mac:** same Apple Account on both. On both, in Settings, Screen Time, turn on "Share Across Devices" (iPhone) / "Share across devices" (Mac).
- [x] **Check that data arrives** (done 2026-12-23, the owner sees the iPhone's apps on the Mac)**:** on the Mac, System Settings, Screen Time, App & Website Activity, choose the iPhone in the device menu. It must show today's or yesterday's apps. It can take some hours after turning it on. **If the iPhone never appears, stop and tell the agent: Task 1 cannot work.**
- [ ] **Before Task 2:** free disk space. On 2026-12-23 the Mac had 8 GB free and no iOS simulator installed. Xcode 27 with a simulator needs roughly 30 GB, the Android tools for Task 5 about 10 GB more (estimates).
- [ ] **Before Task 2:** check the iPhone's version in Settings, General, About. Its screens look like iOS 27. If it is, install Xcode 27. The Mac has Xcode 26.6, which contains the iOS 26.5 SDK. Apple's page does not say that it can install on iOS 27.
- [ ] **Before Task 3:** add the Apple Account in Xcode, Settings, Accounts. Turn on Developer Mode on the iPhone (Settings, Privacy & Security) and connect it once by cable.

## Facts already checked

Do not research these again.

**Format of a synced day.** Column "Data" of the table "TrackApp Days" is base64 of **raw DEFLATE without a zlib header** (Apple's `.zlib` is raw), of this JSON with sorted keys. In JavaScript use `pako.inflateRaw` and `pako.deflateRaw`, not `inflate`. Swift reads what other raw DEFLATE writers produce. Test sample:

```
{"apps":{"com.apple.Safari":{"category":"browsing","hours":{"10":30,"9":60},"name":"Safari","seconds":90}},"device":"Test Phone","visits":[{"app":"com.apple.Safari","end":1797000090,"link":"#coding#Code review","start":1797000000}]}

ZY7BCsIwEER/pWyvoUQES3P1BwS9iYeYrG2wzZYktkjJv7stggf3tOy82ZkF9DhGUAsYGiree6zO+qGD2246YUvhDQrugebofAsCOnqFzbKToPZSQAPqILMArwdk9OsXENGQt4w2MrNscXJmBS4YU3HqyCNDk4suMXNd1iqs/hURgN6C2tVNLXkaTuydfzJaGrLcqTySxSLwe5zX2KRD+vFS5lv+AA==
```

- `hours` maps the local hour (0 to 23) to seconds. `link` is optional and is always an activity code, `#category#name`.
- The row's title "Key" is `yyyy-MM-dd|<12 hex characters of the device>`. "Day" and "Device" are also set.
- Text values are split into parts of at most 2,000 characters, at most 100 parts.
- Notion: header `Notion-Version: 2026-03-11`, at most 3 requests a second, wait for `Retry-After` on 429 and 529. Rows are queried at `POST data_sources/<id>/query`. See `NotionClient.swift` and `NotionSync.swift`.

**iPhone usage on the Mac.** From two MIT-licensed projects, [nichtlegacy/screentime](https://github.com/nichtlegacy/screentime) (`src/screentime/sources/biome.py`, reported to work on macOS 27) and [cclgroupltd/ccl-segb](https://github.com/cclgroupltd/ccl-segb). Not yet seen on the owner's Mac, because reading it needs Full Disk Access.

- Folder: `~/Library/Biome/streams/restricted/App.InFocus/remote/<device UUID>/`. Files with only digits as name, in number order. `App.InFocus/local` is the Mac itself: ignore it.
- Device list: `~/Library/Biome/sync/sync.db`, table `DevicePeer`, columns `device_identifier` (the folder name), `name`, `platform` (2 = iOS and iPadOS, 4 = macOS, 5 = tvOS). Open it with `file:...?mode=ro&immutable=1` so TrackApp never touches Apple's files. This ignores the newest changes in `sync.db-wal`: if a device folder has no entry, copy both files to a temporary folder and read the copy there. Still no entry: skip the folder, it can be an Apple TV.
- macOS keeps about four weeks.
- All numbers are little-endian. Two file versions exist:

| | Version 1 | Version 2 |
|---|---|---|
| Recognize | bytes 52 to 55 are `SEGB` | bytes 0 to 3 are `SEGB` |
| Header | 56 bytes. UInt32 at 0: offset where data ends | 32 bytes. Int32 at 4: number of entries |
| Records | from 56 on: 32-byte header (Int32 length, Int32 state, Double, Double, UInt32 CRC, Int32), then data, then padding to a multiple of 8 in the file | from 32 on: UInt32 CRC, Int32, then data. Padding to a multiple of 4 |
| Index | none | last 16 × entries bytes: Int32 end offset (counted from byte 32), Int32 state, Double time. Sort by end offset |

- State 1 = written: use it. Skip 3 (deleted), 4 (empty) and others. The CRC is zlib's CRC-32 of the data: skip records where it differs.
- In version 2 skip an index entry with state 4 or one whose length would be under 8 bytes. Two entries can share an end offset: they describe the same data.
- The data is a protobuf message. Field 3 (varint): 1 = came to the front, 0 = left it. Field 4 (double): seconds since 2001-01-01 UTC. Field 6 (string): app ID. Ignore the other fields.

**Android.** `UsageStatsManager.queryEvents` with permission `PACKAGE_USAGE_STATS`, which the user grants in the system's "Usage access" settings. Events are kept "for a few days". It returns null while the device is locked after a restart. Event types: 1 resumed, 2 paused, 15 screen on, 16 screen off, 17 lock screen shown, 18 hidden, 23 stopped, 26 shutdown, 27 startup.

**Free Apple Account.** Apps stop after 7 days, at most 3 apps per device and 10 app IDs. Family Controls is not available.

**Versions on 2026-12-23.** Expo 58.1.5 (React Native 0.88, Node 22.13 or newer, Xcode 26.4 or newer), `expo-background-task` 58.0.16 (15 minutes at the least on Android), `expo-secure-store`, `expo-file-system`, `react-native-svg` 15.16.2, `pako` 3.0.3. The Mac has Node 22.19, no Android SDK and no real Java.

## Review Focus

- macOS has deleted records older than four weeks: saved days keep their time.
- The iPhone's data for yesterday arrives today: yesterday's row in Notion is updated too.
- Notion is disconnected or changed: the iPhone's history on this Mac stays, unlike the other Mac's copy.
- An app was in front when the data ended, or its end is missing: no visit of many hours appears.
- The mobile app reads a damaged row or one from a newer version: it skips that row and shows the rest.

---

### Task 1: The Mac collects iPhone time

**Files:**
- Create: `Sources/TrackApp/SegmentFile.swift` (file format and protobuf), `Sources/TrackApp/PhoneVisits.swift` (events to visits, no side effects), `Sources/TrackApp/PhoneUsage.swift` (reading, saving, app names), `Sources/TrackApp/PhoneSettingsView.swift`
- Modify: `OtherDevices.swift`, `NotionSync.swift`, `SettingsView.swift`, `TrackAppMain.swift`, `AppCategory.swift`, `README.md`
- Test: `Tests/TrackAppTests/SegmentFileTests.swift`, `PhoneVisitsTests.swift`, `PhoneUsageTests.swift`, `NotionSyncTests.swift`

**Interfaces:**
- Consumes: `Visit`, `DeviceDay`, `OtherDevices.save(_:_:of:)`, `JSONFile`, `DataStore.dayString(for:)`, `NotionSync.Config`
- Produces:

```swift
enum SegmentFile { static func records(_ file: Data) -> [Data] }      // state 1 and correct CRC only, never crashes
struct FocusEvent: Equatable { let app: String, time: Double, gained: Bool; init?(_ record: Data) }
enum PhoneVisits {
    static func visits(_ events: [FocusEvent]) -> [Visit]
    static func union(_ a: [Visit], _ b: [Visit]) -> [Visit]
    static func byDay(_ visits: [Visit]) -> [String: [Visit]]         // splits at local midnight
    static func macID(_ app: String) -> String                        // com.google.chrome.ios -> com.google.Chrome
}
@MainActor final class PhoneUsage: ObservableObject {
    enum Status: Equatable { case off, needsAccess, noDevices, done(Date) }
    struct Device: Identifiable { let id: String; var name: String; var lastUsed: Date? }
    @Published var isOn: Bool
    @Published private(set) var status: Status
    @Published private(set) var devices: [Device]
    /// Tests pass a temporary folder and a lookup that needs no internet.
    init(library: URL, others: OtherDevices, defaults: UserDefaults, lookup: @escaping (String) async -> (name: String, genre: String)?)
    func refresh() async
}
```

- [ ] **Step 1: Failing tests for the file format.** Helpers in the test build version 1 and version 2 files from records. Tests: both versions return their records in order; deleted, empty and wrong-CRC records are skipped; two index entries with the same end; a file cut off at every length from 0 to full, and a file with any one byte changed, return without crashing (counts and lengths can be negative or huge); `FocusEvent` reads fields 3, 4 and 6, ignores unknown ones, and is nil without an app or time.
- [ ] **Step 2: Implement `SegmentFile` and `FocusEvent`.** Check every length before reading. The input is another program's file.
- [ ] **Step 3: Failing tests for visits.**
  - gain A at 0, lose A at 60 gives one visit of 60 seconds
  - gain A at 0, gain B at 30 ends A at 30
  - a second gain of A keeps the first start
  - an app still in front at the end gives no visit yet
  - losing B while A is open changes nothing
  - `com.apple.SpringBoard` gives no visit, but ends the app before it
  - a visit over midnight becomes two, one per day
  - `union` of the same visits changes nothing. Visits of the same app that overlap become one, from the earliest start to the latest end: when macOS deletes the first record of a visit, a later record gives the same visit with a later start, which must not count twice. Visits that only touch stay separate. The result is sorted by start
- [ ] **Step 4: Implement `PhoneVisits`.** `Visit.start` and `end` are whole seconds since 1970: add 978,307,200 to the 2001 time. Skip visits of 0 seconds. Start `macID` with these pairs, all IDs on the left confirmed in the App Store lookup: `com.apple.mobilesafari` → `com.apple.Safari`, `com.google.chrome.ios` → `com.google.Chrome`, `com.apple.mobilemail` → `com.apple.mail`, `com.apple.facetime` → `com.apple.FaceTime`, `com.tinyspeck.chatlyio` → `com.tinyspeck.slackmacgap`, `com.microsoft.Office.Outlook` → `com.microsoft.Outlook`, `com.microsoft.skype.teams` → `com.microsoft.teams2`, `us.zoom.videomeetings` → `us.zoom.xos`, `com.brave.ios.browser` → `com.brave.Browser`, `com.anthropic.claude` → `com.anthropic.claudefordesktop`.
- [ ] **Step 5: Failing tests for `PhoneUsage`,** with a temporary folder in place of `~/Library`: finds only platform 2; a missing permission gives `.needsAccess`; an empty folder gives `.noDevices`; a second refresh with older records gone keeps the saved visits; switched off, it opens no file; the user's device name survives a refresh; after the Mac's time zone changed, a visit that is already saved under the day before or after is not saved again; an unnamed device is called "iPhone"; a pair added to `macID` later does not make saved visits count twice.
- [ ] **Step 6: Implement `PhoneUsage`.**
  - The device ID is the first 12 hex characters of SHA-256 of `trackapp <folder UUID>`, like `NotionSync.thisMac`.
  - Read away from the main thread, at launch and every 5 minutes. If no file of a device changed in size or date, do nothing. Otherwise read all its files again, so there is no reading position to keep.
  - Apply `macID` to the read **and** the saved visits before comparing them. Ask the lookup for the name with the iPhone's own ID.
  - Leave out read visits that the saved day before or after already covers. Then a new day is `union(saved, read)`, saved with `OtherDevices.save`. Rebuild a day only when its visits changed. Build `apps` from the visits: `seconds`, `hours` and `name`, `category`. This makes a day depend only on its visits.
  - Tell "not allowed" (`EPERM`, `EACCES`) from "does not exist": only the first is `.needsAccess`.
  - Clean device names like `NotionSync.connect` does: no commas, at most 50 characters.
  - Read SQLite with the system's `SQLite3`.
  - Names: `https://itunes.apple.com/lookup?bundleId=<id>&country=<region>`, `trackName` and `primaryGenreName`, once per app, saved in a file. Without an answer, show the last part of the ID and try again the next day. Category: `AppCategory.guess` for known IDs, then "Social Networking" → communication, "Developer Tools" → coding, else other. The user's own choice still wins in `CategoryStore`.
- [ ] **Step 7: Failing tests for sync,** in `NotionSyncTests` with `FakeNotion`:
  - iPhone days appear on the other Mac under the iPhone's name
  - yesterday's late data updates yesterday's row
  - the sync does not delete the iPhone's rows while sending the Mac's, or the other way round
  - two Macs that both collect the same iPhone end with the same row and then stop writing
  - a fresh install gets iPhone days older than four weeks back from Notion
  - disconnecting keeps the iPhone's days and removes the other Mac's
- [ ] **Step 8: Implement sync.**
  - `OtherDevices` gets `var collected: Set<String>`, saved in the defaults. `clear()` keeps these devices and their names. A device stays in the set when the switch is turned off, so its history is never cleared.
  - `NotionSync.rows(for:_:)` takes the device ID and the `DeviceDay` instead of always using this Mac. `upload` adds the collected devices' days of the last 7 days, or all days when `needsAllDays` is set.
  - The clean-up at the end of `upload` compares only the day (`prefix(10)`). It must compare day and device (`prefix(23)`), or it moves other rows to the trash.
  - `fetch` still skips this Mac's rows. For a collected device it saves the `union` of the fetched and the local visits, under the local device name. App names that are unknown here come from the fetched day.
  - Take the category of each app from `CategoryStore` when sending, as for the Mac's own apps, so a choice made on this Mac reaches the others.
- [ ] **Step 9: Settings tab "Phone"** as in the spec. The button opens `x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`. Say that TrackApp may need a restart after allowing it. The segmented control has to fit five tabs: check the width by rendering the window.
- [ ] **Step 10:** `swift build --build-tests`, then `swift test --skip-build`. All tests pass, including the 98 from before.
- [ ] **Step 11: Check with real data. This decides whether the approach works.** `./build.sh`, then ask the owner to turn on the switch and Full Disk Access. Then:
  - List the app IDs with their totals. Look for system screens that are not real use, such as the lock screen, and skip them too.
  - Compare yesterday per app with Screen Time on the iPhone. Expect a difference under 5% for the top five apps. If it is larger, find out why before going on. Look first at visits longer than 3 hours, where an end may be missing. If there are any, add a rule for them with a test, based on what the records show.
  - Note how late the data arrives, and put that in the README.
  - **If there is no usable data, stop.** Tell the owner, and propose the Shortcuts fallback from the spec.
- [ ] **Step 12:** README: what it needs, how to turn it on, how late it is. Open the pull request.

### Task 2: Mobile app that shows all devices

**Files:**
- Create: `mobile/` with `npx create-expo-app@latest`, TypeScript, tabs with `expo-router`
- `mobile/src/notion.ts`, `deviceDay.ts`, `cache.ts`, `usage.ts`, `timeText.ts`, `categories.ts`, screens in `mobile/app/`
- `Tests/Fixtures/device-days.json`, read by both Swift and Jest
- Modify: `.gitignore` (`mobile/node_modules`, `mobile/ios`, `mobile/android`, `mobile/.expo`, `mobile/.env.local`), `README.md`

**Interfaces:**
- Produces:

```ts
type Category = 'coding' | 'communication' | 'browsing' | 'other'
type Visit = { app: string; start: number; end: number; link?: string }
type DeviceDay = { device: string; apps: Record<string, { name: string; seconds: number; hours: Record<string, number>; category: Category }>; visits: Visit[] }
unpack(data: string): DeviceDay | null          // null for damaged or newer rows
pack(day: DeviceDay): string
connect(token: string, pageLink: string): Promise<{ daysTable: string; usageTable: string }>
fetchDays(since?: Date): Promise<Date>          // saves into the cache, returns the newest edit seen
appTotals(days: DeviceDay[]): { id: string; name: string; category: Category; seconds: number }[]
screenSeconds(days: DeviceDay[]): number        // overlapping time counts once
timelineRows(days: DeviceDay[]): { id: string; name: string; blocks: { start: number; end: number; device: string }[] }[]
```

- [ ] **Step 1: Shared fixture.** Two made-up devices on one day, with overlapping visits, a website code, and the expected app totals and screen time. A Swift test checks it against `DeviceUsage`. Jest checks the same file, so both apps always show the same numbers. Set the time zone in both tests.
- [ ] **Step 2: Failing Jest tests.** `unpack` reads the sample above; `pack` then `unpack` returns the same day; damaged base64, damaged JSON and an unknown category return null; totals and screen time match the fixture; `timeText` gives the same text as `TimeText.swift`.
- [ ] **Step 3: Implement** `deviceDay.ts`, `usage.ts`, `timeText.ts`, `categories.ts` (colors from `AppCategory.swift`).
- [ ] **Step 4: Failing tests for Notion** with a fake `fetch`: finds the two tables in the page; follows `next_cursor`; waits for `Retry-After`; a wrong token gives the same message as on the Mac; accepts only keys of the form `yyyy-MM-dd|<12 hex>`; the second fetch asks only for rows edited since the last one, minus 120 seconds, because Notion rounds to the minute.
- [ ] **Step 5: Implement** `notion.ts` and `cache.ts`. The token goes into `expo-secure-store`, days into files, one per device and day, as on the Mac. Notion's tables are created only by the Mac: if they are missing, say "Connect a Mac first."
- [ ] **Step 6: Screens** as in the spec. Fetch when the app opens or comes back to the front, at most once a minute, and on pull to refresh. Draw the timeline with `react-native-svg`. Every block and row has an accessibility label. Text follows the system's size. On a tablet, limit the width of lists and give the timeline the full width.
- [ ] **Step 7:** `npx tsc --noEmit`, `npx jest`, `npx expo-doctor`. Then look at each screen in the iOS simulator (needs a simulator installed in Xcode) with made-up data: light, dark, large text, no data, offline.
- [ ] **Step 8:** README, pull request.

### Task 3: Install on the iPhone and keep it working

**Files:** `mobile/install-iphone.sh`, `mobile/com.tuum.trackapp.mobile-refresh.plist` (template), `mobile/.env.example` with `APPLE_TEAM_ID=` and `IPHONE_ID=`, `README.md`

- [ ] **Step 1: Build and install by hand once.** `npx expo prebuild -p ios`, then `xcodebuild -configuration Release -allowProvisioningUpdates DEVELOPMENT_TEAM=$APPLE_TEAM_ID`, then `xcrun devicectl device install app --device $IPHONE_ID <path>.app`. Release, so the app needs no computer to run. The owner trusts the developer profile on the iPhone once.
- [ ] **Step 2: Put these into the script.** It stops with a clear message when a setting, the phone or disk space is missing, and keeps a log.
- [ ] **Step 3: Schedule it** with a LaunchAgent, every day and at login. The script reads the date in the installed build's `embedded.mobileprovision` and ends at once if more than 2 days are left. So there are two days of retries. With less than a day left, show a macOS notification.
  - Installing again only helps with a **new** provisioning profile. Xcode may reuse the one it has. Compare the expiry date before and after. If it did not move, delete this app's cached profile and build again.
  - Background jobs don't have the terminal's `PATH`, and Node comes from nvm here: save the full path of `node` when setting up the job. Copy `.env.local` into the clone, and run `npm ci` after each pull.
  - macOS blocks background jobs from reading `~/Documents`, where the repository is. Let the job use its own clone in `~/Library/Application Support/TrackApp Mobile/`, and pull `main` before building.
  - Installing the agent changes the owner's login items: ask before doing it, and document how to remove it.
- [ ] **Step 4: Check.** Install over Wi-Fi without the cable, both with the phone locked and unlocked, and write down what works. After reinstalling, the token and cached days are still there. Add a switch to the script that ignores the date, and run the job with it through `launchctl kickstart`, not from the terminal, so that permissions are really tested.
- [ ] **Step 5:** README, pull request.

### Task 4: Automatic live time on the iPhone

Needs Task 3. A hybrid: the Mac keeps the exact history (Task 1), and Shortcuts tells the iPhone app at once when an app opens or closes. After a one-time setup there is no tap per use.

What is known:
- **Works, tested on the owner's iPhone:** one automation for several apps ("When Facebook or YouTube is Opened", "Notify" off), with "Get Current App" and "Show Notification". It ran by itself in both apps, and each banner named the right app.
- **Not tested:** "Is Closed", many apps in one automation, whether every opening is caught, and whether "Get Current App" passes more than the name to TrackApp's action.
- **On closing, the app is not known:** by then another app or the home screen is in front, so "Get Current App" would name the wrong one. So a close carries no app.
- **iOS 27** can add automations from inside an app, according to the guide of the app "one sec".
- **Ruled out:** drawing over other apps (iOS doesn't allow it), a floating video window (Apple allows starting it only while its own app is on screen, so TrackApp would flash up), and a Live Activity as a timer over apps (the owner's iPhone 12 Pro Max has no Dynamic Island).

**Files:** `mobile/modules/app-events/` (Swift, a local Expo module with the App Intents), `mobile/src/liveSessions.ts`, setup screen in `mobile/app/`, `README.md`

**Interfaces:**

```ts
type AppEvent = { app: string | null; time: number }                             // app name when opened, null when closed. Seconds since 1970
sessions(events: AppEvent[], now: number): { app: string; start: number; end: number }[]
todaySeconds(events: AppEvent[], app: string, now: number): number
```

- [ ] **Step 1: Test "Is Closed" on the iPhone** with a second automation and a banner with the time: going to the home screen, switching straight to another app, and locking the phone. Note the order in which the close of the old app and the opening of the next one arrive.
- [ ] **Step 2: Failing tests for `sessions`,** and the same cases for the Swift side: open then close; opening B ends A; a close within 2 seconds after an opening belongs to the app before it and is ignored; a missing close ends at the next open, and counts at most 30 minutes; the same app opened twice; midnight; events out of order.
- [ ] **Step 3: See TrackApp's actions in Shortcuts.** iOS finds App Intents by reading the app itself, and may miss those inside a library, which local Expo modules are. Start with one empty action and check that Shortcuts lists it. If not, move the intents into the app target with an Expo config plugin.
- [ ] **Step 4: App Intents** "App opened", with the result of "Get Current App" as input, and "App closed" without input. They run without opening TrackApp, save the event, and return a text such as "YouTube: 48m today on this iPhone". They must finish without React Native running, so this logic is in Swift.
- [ ] **Step 5: Banners.** The automation shows the returned text with the Shortcuts action "Show Notification". That way the first banner doesn't depend on whether iOS lets an intent post one. Further banners after 15, 30 and 60 minutes in the app are local notifications, scheduled on "opened" and cancelled on "closed". Check that iOS delivers them.
- [ ] **Step 6: Live time in the app.** Today shows the iPhone's live sessions, marked "live", only for time after the Mac's last iPhone data. Never add both for the same time, and never send live sessions to Notion.
- [ ] **Step 7: Setup screen:** how to add the two automations and choose the apps, and when each app last reported, so a broken automation is noticed. If only the name arrives, match it to the Mac's app by name, and let the owner correct a wrong match.
- [ ] **Step 8: The owner uses it for a day.** Compare with the iPhone's Screen Time. Write down missed events, the delay when opening an app, extra banners from Shortcuts itself, and what happens when the phone is locked while an app is open.
- [ ] **Step 9:** README, pull request.

### Task 5: Track the Android tablet

Start when the owner has the tablet at hand. Tasks 1 to 4 don't depend on it.

**Files:** `mobile/modules/usage-events/` (Kotlin, a local Expo module), `mobile/src/androidVisits.ts`, `mobile/src/upload.ts`, `README.md`

**Interfaces:**

```ts
hasUsageAccess(): boolean
openUsageAccessSettings(): void
usageEvents(since: number): { app: string; type: number; time: number }[] | null   // milliseconds. null while locked
appInfo(ids: string[]): Record<string, { name: string; category: number }>
deviceId(): string                                                                  // 12 hex, SHA-256 of "trackapp " + ANDROID_ID
androidVisits(events, ignored: Set<string>): Visit[]
upload(day: string, value: DeviceDay): Promise<void>
```

- [ ] **Step 1: Tools.** JDK and Android command-line tools (ask before installing), then `npx expo run:android --device`. Check in Expo's documentation how the installed SDK creates a local module (`create-expo-module` with `--local`).
- [ ] **Step 2: Failing tests for `androidVisits`:** type 1 opens an app and ends another; 2 or 23 of the open app ends it, unless the same app resumes in the same second (a new screen of the same app); 16, 17 and 26 end it; the launcher and system UI give no visit; an open app at the end gives no visit yet; midnight splits a visit.
- [ ] **Step 3: Implement** the module and `androidVisits`. Keep visits with the same `union` rule as in Task 1, because Android deletes events after a few days. Map IDs to the Mac's, such as `com.android.chrome` → `com.google.Chrome`.
- [ ] **Step 4: Failing tests for `upload`,** the same cases as in `NotionSyncTests`: only changed rows; a lost reply makes no duplicate (look a row up by key before creating it); offline; a row deleted in Notion; text parts of 2,000 characters. It writes both tables, "TrackApp Usage" with type "App".
- [ ] **Step 5: Implement `upload`.** Run it when the app opens and with `expo-background-task` every hour. Nothing is lost if Android delays it, as long as it runs every few days: say so in Settings and show the last run.
- [ ] **Step 6: Check on the tablet.** Compare a day with Android's Digital Wellbeing, expect under 5% difference for the top five apps. Restart the tablet, leave it locked, and check that nothing breaks. Leave it for a day without opening the app and check that the background task ran. Some makers stop background work: note what the owner's tablet needs.
- [ ] **Step 7:** Release build signed with a key that stays outside the repository, installed with `adb install`. The same key has to be used for every update. README, pull request.

### Task 6: Floating timer on Android

Needs Task 5. Reuses its `usageEvents` and visits.

**Files:** `mobile/modules/floating-timer/` (Kotlin, a local Expo module), Settings screen in `mobile/app/`, `README.md`

**Interfaces:**

```ts
canDrawOverApps(): boolean
openOverlaySettings(): void
startTimer(today: Record<string, { name: string; seconds: number }>): void   // all devices, by the tablet's app ID, without today's local time
stopTimer(): void
```

- [ ] **Step 1: Tests first** for the logic without Android parts: the text for an app is the other devices' seconds plus today's local seconds plus the running visit; the session restarts when the app changes; nothing shows on the home screen or while the screen is off; a new day starts at 0.
- [ ] **Step 2: Implement.** A foreground service adds a native view as `TYPE_APPLICATION_OVERLAY`. Permissions: `SYSTEM_ALERT_WINDOW`, granted by the user under "Display over other apps", `FOREGROUND_SERVICE` with the type that the target SDK asks for, and `POST_NOTIFICATIONS`. Read new events once a second while the screen is on, never while it is off. Only the timer takes touches: everything around it reaches the app below.
- [ ] **Step 3:** Drag to move, remember the position per orientation, tap to switch between full and time only. Stay inside the screen after rotation and in split screen.
- [ ] **Step 4: Automatic.** Once turned on, the timer starts by itself, also after a restart of the tablet.
- [ ] **Step 5: Check on the tablet:** switch between apps, rotate, split screen, full-screen video, lock and unlock, restart. Write down how many seconds the timer needs to notice a new app, and the battery use over a day.
- [ ] **Step 6:** README, pull request.

## Not checked yet

- Whether the "Is Closed" automation is reliable. Without it, an app's time ends when the next chosen app opens, or after at most 30 minutes. Task 4, step 1.
- Whether the files that TrackApp reads hold the iPhone data that System Settings shows, how late it arrives, and which system screens it contains. Task 1, step 11 answers it.
- Whether Xcode renews a free provisioning profile before it ends. Task 3, step 3.
- Whether Xcode 26.6 can install on an iPhone with iOS 27, and whether installing over Wi-Fi works while the phone is locked.
- Whether App Store lookups find every app. Apps missing from the owner's store region keep their ID as name.
