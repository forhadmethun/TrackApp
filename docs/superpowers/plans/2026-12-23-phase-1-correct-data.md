# Phase 1: Correct Data Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Save correct usage per app, per day and per hour, so later phases can build reports on it.

**Architecture:** `DataStore` owns the active day and always saves to it, so usage can't land on another day. The 1-second tick checks for a new day and a new hour, which replaces the midnight timer, the wake check and the repeating notification.

**Tech Stack:** Swift 5.9, AppKit, XCTest. No new dependencies.

**Spec:** `docs/superpowers/specs/2026-12-23-reports-and-attached-timer-design.md`, section 1.

## Global Constraints

- macOS 14 or newer.
- No new macOS permissions.
- `usage.json` files written by earlier versions load unchanged.
- A file that fails to load is kept aside, never overwritten.

## Review Focus

- The Mac sleeps from Friday to Monday: Friday keeps its usage, Monday starts at zero.
- A time zone change moves the date back to a day with saved data: that data is loaded, not overwritten.
- `usage.json` is damaged: it is renamed, and tracking starts empty.
- Upgrade in the middle of a day: the day keeps its total, and hours start from the upgrade.
- The Mac wakes at 9:12: no late 9:00 digest appears.

---

### Task 1: Hourly saving, day changes and reset

**Files:**
- Modify: `Sources/TrackApp/UsageTracker.swift`, `Sources/TrackApp/DataStore.swift`, `Sources/TrackApp/TrackAppMain.swift`
- Test: `Tests/TrackAppTests/DataStoreTests.swift`

**Interfaces:**
- `UsageTracker.AppUsage.hours: [Int: TimeInterval]`: local hour (0 to 23) to seconds.
- `UsageTracker.restore(bundleID:name:icon:seconds:hours:)`
- `DataStore.init(fileURL: URL = DataStore.defaultURL, now: Date = Date())`
- `DataStore.flush(_ tracker: UsageTracker)`: replaces the active day's records.
- `DataStore.rollOverIfNeeded(_ tracker: UsageTracker, now: Date = Date())`
- JSON record: optional `hours`, an object of hour to whole seconds. Missing means no hourly detail.

- [ ] Write failing tests: old file loads and keeps its totals; hours survive a save and load; a tick is counted in the hour it started; reset survives a relaunch; Friday to Monday; date moving back; damaged file kept aside.
- [ ] Run `swift test --filter DataStoreTests`. Expected: does not compile.
- [ ] Implement. Remove `midnightTimer`, `scheduleMidnightTimer`, `handleMidnightReset`, `checkDayRollover`, the wake observer and the `lastActiveDay` default. Call `rollOverIfNeeded` before each 1-second tick.
- [ ] Ask before "Reset Today's Stats" clears the day. Ignore TrackApp itself in `ActivityMonitor.update`, or the dialog would restart the session timer.
- [ ] Run `swift test`. Expected: all pass. Commit.

### Task 2: Any input counts as activity

**Files:**
- Modify: `Sources/TrackApp/ActivityMonitor.swift`

- [ ] Replace the mouse-only check in `checkIdle` with `kCGAnyInputEventType` (`CGEventType(rawValue: ~0)`).
- [ ] Check with a script that the value follows the most recent of keyboard and mouse input. Commit.

### Task 3: Current totals in the hourly digest

**Files:**
- Create: `Sources/TrackApp/HourlyDigest.swift`
- Modify: `Sources/TrackApp/TrackAppMain.swift`
- Test: `Tests/TrackAppTests/HourlyDigestTests.swift`

**Interfaces:**
- `struct HourlyDigest { init(now: Date); mutating func isDue(now: Date) -> Bool }`

- [ ] Write failing tests: due once at 10:00 after a 9:30 start; not due again at 10:00:30; not due at launch during minute 0; not due on waking at 9:12.
- [ ] Implement: due in minute 0 of an hour other than the last one seen.
- [ ] Send the notification when due, with the totals of that moment. Send nothing when nothing is tracked. Remove the old repeating request at launch.
- [ ] Run `swift test`, install, and check that the saved file has hours and keeps the earlier totals. Commit.
