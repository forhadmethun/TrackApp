# TrackApp: reports, attached timer and limits

Status: waiting for approval
Date: 2026-12-23

## Why

TrackApp answers one question: how long am I using which application? Today it answers only for the current day, and the floating timer has a fixed look and does not follow its window. This design adds history you can filter, a timer that belongs to its window, and gentle limits.

## Goals

- See time per application for any range of days and hours.
- The timer stays attached to its window, and its look is yours to set.
- Set a daily limit for an app and a daily goal for a category.
- The saved numbers are right.

## Not included

- Break reminders, focus sessions and focus scores. A separate break-reminder app does these.
- Blocking apps, website tracking, CSV export, sync or accounts.

What would make this a failure: the app nags, needs extra macOS permissions, or uses noticeable battery.

## What you will see

### 1. Correct data

Five existing problems are fixed first, because reports are only as good as the data.

| Problem today | After |
|---|---|
| Typing for 60 seconds without moving the mouse counts as idle | Any keyboard, mouse or scroll input counts as activity |
| "Reset Today's Stats" returns after a restart, because the saved day is not cleared | The saved day is cleared too, after a confirmation |
| After sleeping over several days, usage is saved under the wrong day | It is saved under the day it happened |
| The hourly notification repeats the text from launch | It shows the current totals |
| Only daily totals are saved | Time is also saved per hour |

Days recorded before this change keep their totals but have no hourly detail.

### 2. Attached timer and Settings

- The timer follows its window while you move or resize it, and when you switch apps.
- If the app has no visible window, the timer uses the same spot on the screen.
- Dragging the timer pauses following. The new spot is remembered.
- Today's total stays the main number. "This session" stays below it.

A Settings window (menu bar, "Settings...", Command-comma) changes the timer live:

| Setting | Choices | Default |
|---|---|---|
| Size | 11 to 56 pt | 13 pt |
| Font | Rounded, Standard, Mono, Serif | Rounded |
| Shows | Full, Compact, Time only | Full |
| Position | 9 spots, inside or outside the window | Right side, a quarter down, inside |
| Opacity | 35 to 100% | 100% |
| Seconds | on, off | on |
| This session line | on, off | on |

The timer's minimize button switches between Compact and your chosen layout.

### 3. Reports window

Opened from the menu bar.

- Filters: Today, Yesterday, Last 7 days, Last 30 days, custom dates, and a time of day such as 9 AM to 5 PM.
- Three numbers: total, daily average, busiest hour.
- One chart: bars per day, or per hour when one day is chosen. Click a day to open it.
- A list of apps with time for the chosen range.
- Every app has a category: Coding, Communication, Browsing or Other. TrackApp guesses it, and you can change it from the app list.
- With a time-of-day filter, days without hourly detail are left out, and the window says so.

### 4. Menu bar summary

Clicking the menu bar icon opens a small panel: today's total, the difference from yesterday, time by hour, top five apps, the timer switch, and buttons for Reports and Settings. Right-click opens the current menu.

### 5. Limits and goals

- A daily limit per app. When you pass it, the timer turns red with a warning icon and you get one notification that day. Nothing is blocked.
- A daily goal per category, shown as a progress bar in the menu bar summary.
- Both are off until you set them.

## Approaches

### Direction

- **Menu bar summary only.** Smallest, but no history.
- **Reports window with the summary on top (chosen).** Answers the main question for any period. More to build.
- **Focus coach.** Sessions, breaks and limits. Mostly duplicates the break-reminder app, so only limits and goals are taken from it.

The owner decided to keep reports in TrackApp, and may remove them later if another app covers the need.

### Following the window

- **Read window positions repeatedly (chosen).** Needs no permission. In a trial it tracked a window moved by code at 60 checks a second using about 3% of one CPU core. A drag by hand is still to be checked.
- **macOS Accessibility notifications.** Uses less power when idle, but the user must grant Accessibility access, and some apps do not report moves.

### Storage

- **Extend the current JSON file (chosen).** Old data keeps working with no conversion.
- **SQLite.** Better for years of data and large queries, but adds a conversion step that this amount of data does not need.

## For the builder

- **Hours:** add an optional map of hour (0 to 23, local time) to whole seconds to each stored app record. A missing map means "no hourly detail". Store only hours with usage. An older file must load unchanged, and a file that fails to load must be kept aside, never overwritten.
- **File size:** the file is rewritten every 30 seconds. Split it by month if it passes a few megabytes.
- **Following:** check about 10 times a second, and 60 times a second while the frame is changing. Stop while the timer is hidden or the Mac is idle. Move without animation while following. Keep the animation for app switches.
- **Position:** `HUDPlacement` already stores the spot as a share of free space. The nine presets are values of it. Add inside or outside.
- **Timer size:** measure the content instead of using the two fixed sizes, because font and size now vary.
- **Settings:** UserDefaults, as the timer position already does.
- **Chart:** Swift Charts, which macOS 14 includes. No new dependencies.
- **Categories:** guess from the app's declared `LSApplicationCategoryType`, plus a short built-in list for browsers. Save only the user's changes.
- **Removable reports:** keep the Reports window in its own folder with one menu entry, so it can be deleted without touching tracking or the timer.
- **Tests:** loading an old file, hour boundaries, midnight, sleep over several days, reset, range filtering, and placement presets.

## Order of work

Each phase is one pull request and leaves a working app.

1. Correct data and hourly saving. First, because history only starts once this is installed.
2. Attached timer and Settings.
3. Reports window and categories.
4. Menu bar summary.
5. Limits and goals.

## Decisions made while writing

These were not discussed, so please check them:

- "Other" is a fourth category for apps that do not fit.
- Resetting today's stats asks for confirmation.
- A limit sends one notification a day and never blocks an app.
- Left-click on the menu bar icon opens the summary, and the menu moves to right-click.
