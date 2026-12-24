# TrackApp: iPhone and Android tablet

Status: planned, see `docs/superpowers/plans/2026-12-23-phone-and-tablet.md`
Date: 2026-12-23

## Why

TrackApp combines the owner's Macs. Time on the iPhone is missing, and an Android tablet follows later. The owner wants to see the whole day across devices, on the phone too, in an app that feels like TrackApp on the Mac.

## The main finding

**An iPhone app cannot track the iPhone for free.** Apple hides other apps' usage from every app. Its Screen Time API needs a paid developer membership, and even then the numbers cannot leave the phone, apart from a restricted option for the EU.

**The Mac can.** When iPhone and Mac use the same Apple Account and Screen Time has "Share Across Devices" on, macOS keeps a copy of which app was in front on the iPhone, with start and end. TrackApp on that Mac can read it.

So the work splits in two:

- **TrackApp on the Mac collects the iPhone's time.** This works without any app on the iPhone.
- **A cross-platform mobile app shows all devices.** On Android it also tracks the device itself, which Android allows.

## Goals

- iPhone time counts in TrackApp's reports, timeline, goals and limits, like another Mac.
- One mobile codebase for iPhone and Android, with a look close to the Mac app.
- Cost nothing. One user, no app store, no own server.

What would make this a failure: it costs money, loses history, shows wrong iPhone numbers without saying so, or stops opening every week.

## Not included

- Live iPhone numbers on the Mac. They arrive through iCloud, usually late, sometimes by hours. Live time shows on the iPhone only.
- Websites on the phone or tablet. The iPhone data holds apps only.
- Blocking apps, and warnings about limits on the phone.
- Editing goals, limits or categories on the phone.
- Home screen widgets.

## How it fits together

```
iPhone ──iCloud (Screen Time)──► personal Mac ──┐
Mac(s) ─────────────────────────────────────────┼──► Notion ──► mobile app, other Mac
Android tablet: the mobile app ─────────────────┘
```

Nothing changes in the Notion tables. The iPhone becomes one more device in "TrackApp Days", written by the Mac.

## What you will see

### 1. On the Mac

Settings gets a tab "Phone":

- A switch "Track my iPhone and iPad", off by default. Turn it on only on the Mac with the same Apple Account.
- If macOS has not allowed it yet: a short explanation and a button that opens Privacy & Security, Full Disk Access.
- The devices found, each with a name you can change and the time of its last data, such as `iPhone, last used 2:10 PM`.

The iPhone then appears in the device filter, reports, timeline and the timer's split, just like the other Mac.

### 2. In the mobile app

```
┌──────────────────────────┐   ┌──────────────────────────┐
│ Today          All ▾     │   │ Timeline   ◂ Wed, Dec 23 ▸│
│ 7h 40m screen time       │   │      9    11   13   15   │
│ Mac 5h 30m  iPhone 2h 10m│   │ Claude  ███░░░░████      │
│                          │   │ Chrome  ░░███░░░░░       │
│ ■ Claude        1h 36m   │   │ YouTube ░░░░░░███░  iPhone│
│ ■ Chrome        1h 00m   │   │                          │
│ ■ YouTube          48m   │   │ 9:02 Claude        42m   │
│ Updated 2:12 PM          │   │ 9:44 Chrome        18m   │
├──────────────────────────┤   ├──────────────────────────┤
│ Today Timeline Reports ⚙ │   │ Today Timeline Reports ⚙ │
└──────────────────────────┘   └──────────────────────────┘
```

- **Today:** screen time, the split per device, apps in order.
- **Timeline:** one day, as on the Mac.
- **Reports:** the last 7 or 30 days, per app and category.
- **Settings:** Notion token and page link, last sync, errors. On Android also the tracking switch.
- Follows the system's light or dark look. Works offline with the last known numbers, and always says how old they are.

### 3. The floating timer

- **Android:** like on the Mac. A small timer floats over every app and shows today's time in that app on all devices, and this session. Drag it anywhere. Turn it on once: after that it starts by itself, also after a restart. Android shows a permanent notification while it runs.
- **iPhone:** no app may draw over others, so the Mac's timer is not possible there. Instead a banner appears by itself when an app opens, such as "YouTube: 48m today", and again after 15, 30 and 60 minutes. It needs a Shortcuts automation, set up once. The same events give the mobile app live iPhone time until the Mac's exact numbers arrive.

## Approaches

### Getting the iPhone's time

- **Read it on the Mac (chosen).** Free, exact start and end, nothing to do on the phone. Needs Full Disk Access for TrackApp, the format is not documented by Apple and can change, and numbers arrive late.
- **Shortcuts automation on the iPhone.** Arrives at once, but has to be set up for chosen apps and can miss events. Used for live time, not for the history. It is also the fallback if the first way fails.
- **Apple's Screen Time API.** Needs the paid membership and keeps the numbers on the phone.

### Building the mobile app

- **Expo / React Native, TypeScript (chosen).** One codebase. The owner's other projects already use React and TypeScript. Builds locally for free. Android tracking needs a small Kotlin module.
- **Flutter.** Equally capable, but a language that none of the owner's projects use.
- **SwiftUI on iPhone, Kotlin on Android.** Could reuse Mac code on the iPhone, but means two apps.
- **Web app.** Never expires on the iPhone, but Notion does not accept requests from web pages, so it needs a server, and it can't track Android.

### Automatic live time on the iPhone

- **Banners from a Shortcuts automation, together with the Mac's history (chosen).** Automatic, and nothing flashes. Tested on the owner's iPhone: one automation covers several apps and knows which one opened. It covers only the apps that are chosen.
- **Floating video window.** Always visible, but Apple allows starting it only while its own app is on screen. Automatic would mean that TrackApp flashes up first.
- **Live Activity.** Over other apps it shows only in the Dynamic Island, which the owner's iPhone 12 Pro Max doesn't have.

### Keeping the iPhone app alive for free

- **A scheduled job on the Mac reinstalls it (chosen).** Apps signed with a free Apple Account stop opening after 7 days.
- **SideStore or AltStore.** Another tool to keep working, and reports about iOS 27 disagree.
- **Paid membership.** 99 USD a year. Ruled out by the owner.

If the app does expire, no data is lost: the Mac collects the iPhone's time without it.

## Privacy and security

- **Full Disk Access is broad.** It lets TrackApp read almost every file of the user, not only this data. macOS offers nothing narrower. TrackApp opens only the paths in the plan, and only when the switch is on. Leave it off on a work Mac.
- Notion receives the iPhone's app names and times, as it does for the Macs.
- To show "YouTube" instead of `com.google.ios.youtube`, TrackApp asks Apple's public App Store lookup once per new app. It sends only the app's ID.
- The Notion token is kept in the Keychain on the iPhone and in the Keystore on Android.
- The repository is public. No token, Apple team ID, device ID or real usage data is ever committed.

## Decisions made while writing

These were not discussed, so please check them:

- The iPhone is tracked by the Mac, not by the app on the phone.
- The same app on phone and Mac counts as one app: Chrome on the iPhone adds to Chrome's time, goals and limits on the Mac.
- The home screen and lock screen do not count.
- The iPhone app only reads. It never writes to Notion.
- No new category such as "Entertainment" now. A Mac with an older TrackApp could not read days that use it. Update both Macs first, then add it as its own change.
- The floating timer on Android is built after tracking works there, because it uses the same data.
- The iPhone comes first. Android starts when the iPhone part is done, but the app is built for both from the start.
