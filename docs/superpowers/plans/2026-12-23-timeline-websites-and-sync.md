# Timeline, Websites and Sync Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show when each app and website was used, and combine two Macs through Notion.

**Architecture:** `UsageTracker` records visits in the same place where it counts time, so both always agree. `DataStore` saves them, one file per day. Sync works on saved data only and keeps a local copy of the other devices, so no view waits for the network.

**Tech Stack:** Swift 5.9, SwiftUI, Swift Charts, XCTest, URLSession, Keychain. No new dependencies.

**Spec:** `docs/superpowers/specs/2026-12-23-timeline-websites-and-sync-design.md`

## Global Constraints

- macOS 14 or newer. No paid service.
- Files written by earlier versions load unchanged. A damaged file is kept aside.
- Links never leave the Mac and are saved without query and fragment.
- Each device writes only its own rows in Notion.

## Review Focus

- The Mac sleeps with an app in front: no visit covers the sleep.
- A call without any input: counted while the call's app is in front, not after it ends.
- A reply from Notion is lost after a row was created: the next sync must not create it twice.
- The clock passes midnight: visits end on the old day and start on the new one.
- A browser hangs or the permission is refused: tracking goes on without the link.

---

### Task 1: Timeline (one pull request)

**Files:** `Visit.swift`, `JSONFile.swift`, `UsageTracker.swift`, `DataStore.swift`, `ActivityMonitor.swift`, `Reports/DayTimeline.swift`, `Reports/DayTimelineView.swift`, `Reports/ReportsView.swift`

**Interfaces:**
- `struct Visit: Codable { app: String; start: Int; end: Int }`, seconds since 1970
- `UsageTracker.visits: [Visit]`, `DataStore.visits(on day: String) -> [Visit]`
- `DayTimeline(visits:names:category:)` with `rows`, `start`, `end`, `list(hidingUnder:)`

- [x] Tests: visits follow switches, idle and pauses; survive relaunch and midnight; damaged file; reset; display-awake check; rows and list.
- [x] Implement, check the rendered window, open the pull request, merge.

### Task 2: Websites (one pull request)

**Interfaces:**
- `Visit.link: String?`, host and path only
- `BrowserTab.script(for bundleID:)`, `BrowserTab.link(from:)`
- `ActivityStore.activity(for link:) -> (name, category)`

- [x] Tests: link cleaning, private windows, activity rules, polling, categories in goals and reports.
- [x] Implement, open the pull request, merge.
- [ ] Check against a real browser. Needs the owner to allow it in macOS.

### Task 3: Notion sync (one pull request)

**Interfaces:**
- `NotionClient(token:send:)`, `SyncEngine.sync()`, `RemoteDays` as the local copy of other devices

- [x] Tests with a fake Notion: first sync, only changed rows, lost reply, offline, too many requests, fresh install, overlap counted once.
- [x] Implement, open the pull request, merge.
- [ ] Check against a real Notion page. Needs the owner's token.
