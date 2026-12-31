# TrackApp

A native macOS app-usage tracker. It shows how long you use each app today,
keeps the history, and attaches a small timer to the window you work in.

## Requirements

- macOS 14 (Sonoma) or newer
- Xcode 15 or newer, or only Apple's Command Line Tools: `xcode-select --install`

## Install or update

```bash
git clone https://github.com/forhadmethun/TrackApp.git
cd TrackApp
./build.sh
open /Applications/TrackApp.app
```

`build.sh` builds the app, quits a running TrackApp and replaces the one in
`/Applications`. To update, run `git pull` in that folder, then the last two
commands again. Your saved times and settings stay.

The app is signed with your own code signing certificate if the Mac has one.
Without one, macOS may ask for permissions again after an update.

A small hourglass appears in the menu bar. The sidebar floats top-right
of your main display by default. Drag it anywhere; its position is remembered.

### Menu bar icon

- **Click:** today's summary, with buttons for Reports and Settings.
- **Right-click** or Control-click: show or hide the sidebar and the timer,
  reset today's stats, launch at login, quit.

## Features

- **Timer:** follows the window of the app you use. It shows today's time and
  the time since you switched to the app. Drag it anywhere, or set its spot,
  size, font, layout and opacity in Settings.
- **Reports:** time per app and category for any days and hours, and a timeline of
  each day.
- **Websites:** time per site and activity, such as code review or mail. Off
  until you turn it on for a browser in Settings. Works in Safari, Chrome, Arc,
  Brave, Dia, Edge and Vivaldi. TrackApp skips private windows, except in Safari
  and Dia, which don't report them.
- **Sync between Macs:** optional and free, through your own Notion page. The
  timer, reports, goals and limits then count all your Macs. See below.
- **iPhone and iPad:** optional. Their time counts in reports, the timeline, goals
  and limits, like another Mac. See below.
- **Goals and limits:** a daily goal per category and a daily limit per app.
  Past a limit, the timer turns red and you get one notification that day.
- **Idle and sleep:** time stops after 60 seconds without keyboard, mouse or
  scroll input, and while the Mac sleeps. Calls and videos keep counting while
  their app is in front.

TrackApp needs no special permissions, except to ask a browser for its open page
and to read your iPhone's time, if you turn those on. Saved links leave out everything after `?` or `#`. Without
sync, everything stays on your Mac, in
`~/Library/Application Support/com.tuum.trackapp`.

## Sync between Macs

1. On Notion's [connections page](https://app.notion.com/developers/connections),
   create a connection with an API token.
2. Make an empty Notion page. In its ••• menu, choose Connections and add yours.
3. In TrackApp, open Settings, Sync. Paste the token and the page link, name the
   Mac and click Connect.
4. Install TrackApp on the other Mac and do step 3 there, with the same token
   and page but another name.

TrackApp creates two tables in that page. "TrackApp Usage" is for you: one row
per day, Mac and app. Rows of type Website are part of their browser's time, so
filter on type App before adding up. "TrackApp Days" is what the Macs read from
each other, so leave it as it is.

Notion gets app names, site and activity names, and times. It never gets links.
The token stays in the Keychain. Numbers of the other Mac are up to about
5 minutes old. The sidebar and the hourly notification show this Mac only.

## iPhone and iPad

macOS keeps a copy of which app was in front on your iPhone. TrackApp reads it, so
nothing has to be installed on the phone.

1. Use the same Apple Account on the iPhone and this Mac. On both, turn on "Share
   Across Devices" in Settings, Screen Time.
2. In TrackApp, open Settings, Phone, and turn on "Track my iPhone and iPad".
3. Click Open System Settings, turn on TrackApp under Full Disk Access, then quit
   and open TrackApp again.

Full Disk Access lets TrackApp read almost all your files, because macOS offers
nothing narrower. It opens only the usage of your devices. Leave it off on a work Mac.

The numbers arrive through iCloud, sometimes hours later. macOS keeps about four
weeks, TrackApp keeps everything it has read. To show an app's name, TrackApp sends
its ID to Apple's App Store lookup once. With sync on, Notion gets the phone's app
names and times too. Apple doesn't document these files, so a macOS update can break
this.

Compared with Screen Time on the iPhone over three days, most apps matched to the
minute. Google Maps and Phone show less here, probably because Screen Time also counts
navigation and calls while the app isn't in front. The total was also lower, by up to
an hour a day beyond that. The reason isn't known; no app on the list explains it.

## Mobile app

`mobile/` holds an app for iPhone and Android that shows the time of all your
devices: today, a timeline and reports. It only reads what the Macs sent to Notion,
so connect a Mac first. In the app, open Settings and enter the same token and page.
The token stays in the Keychain or Keystore of the device. Without internet, the app
shows the last known numbers and their age.

It needs Node 22.13 or newer, Xcode 26.4 or newer with an iOS simulator, and a
current CocoaPods (`brew install cocoapods`):

```bash
cd mobile
npm ci
npm run check
npm run ios
```

### On your iPhone, for free

An app signed with a free Apple Account stops opening after 7 days. A script installs
it, and can do so again by itself before that. No saved data is lost.

1. In Xcode, open Settings, Accounts, and add your Apple Account.
2. On the iPhone, turn on Developer Mode under Settings, Privacy & Security, and
   connect the iPhone by cable once.
3. In `mobile`, copy `.env.example` to `.env.local` and fill in the two IDs.
4. Run `./install-iphone.sh`. The first time, trust your developer profile on the
   iPhone under Settings, General, VPN & Device Management.
5. Run `./install-iphone.sh --schedule` to check every day and at login. It installs
   again when 2 days or less are left, and shows a notification when less than a day
   is left and that failed.

`--schedule` adds a login item and keeps its own copy of this repository, because
macOS keeps background jobs out of `~/Documents`. The copy and the log `install.log` are
in `~/Library/Application Support/TrackApp Mobile`. `./install-iphone.sh --unschedule`
removes the login item and the copy.

### See your time while you use an app on the iPhone

TrackApp can show a banner with today's time when you open an app, and again every 5
minutes. iOS doesn't tell an app which other apps are used, so Apple's Shortcuts does:

1. In TrackApp on the iPhone, open Settings and tap Allow banners.
2. In Shortcuts, make an automation: When (your apps) is Opened. Add Get Current App,
   then TrackApp's App opened.
3. Make a second one for the same apps: When (your apps) is Closed. Add only TrackApp's
   App closed.

This time stays on the iPhone. The exact history still comes from the Mac. iOS doesn't
report a close when you lock the iPhone inside an app, so one visit counts at most 30
minutes, and the banners stop then too.

`Tests/Fixtures/device-days.json` is checked by the tests of both apps, so they show
the same numbers.

## Project layout

```
Sources/TrackApp/
├── TrackAppMain.swift       # app delegate, menu bar icon, notifications
├── ActivityMonitor.swift    # active app, idle and sleep
├── UsageTracker.swift       # today's time per app
├── DataStore.swift          # saved days
├── AppTimerHUD*.swift, HUD*.swift, WindowFinder.swift   # floating timer
├── FloatingPanel.swift, SidebarView.swift               # sidebar
├── TodaySummaryView.swift   # panel under the menu bar icon
├── SettingsView.swift, LimitsView.swift, LimitStore.swift
├── NotionSync.swift, NotionClient.swift, OtherDevices.swift, SyncSettingsView.swift   # sync
├── PhoneUsage.swift, PhoneVisits.swift, SegmentFile.swift, PhoneSettingsView.swift    # iPhone and iPad
├── AppCategory.swift        # category of each app
├── BrowserTab.swift, ActivityStore.swift, Website*.swift   # websites
└── Reports/                 # Reports window
```

The mobile app is in `mobile/src`: screens in `app/`, Notion in `notion.ts`, saved
days in `cache.ts`, totals in `usage.ts`.

Run the tests with `swift test`, and `npm run check` in `mobile`.
