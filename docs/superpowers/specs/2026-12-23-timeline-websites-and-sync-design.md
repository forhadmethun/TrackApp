# TrackApp: timeline, websites and sync

Status: built 2026-12-23
Date: 2026-12-23

## Why

TrackApp shows how long each app was used on one Mac. The owner uses two Macs and spends much of the day in browsers. This design answers: how long did I use my computers today, both together, and was it spent on the right things?

## Goals

- See what was used from when to when, as a timeline.
- See time per website, link and activity, such as "Code review" or "Mail".
- Know at the end of the day how long both Macs were used, without running a server.
- Cost nothing. There is one user.

What would make this a failure: it costs money, loses history, slows the Mac down, or sends full links out of the Mac.

## Not included

- iPhone, Android tablet and a phone app. They come later, see the end.
- Window titles, page titles and page content.
- Time per project inside a terminal or an editor. Claude Code in a terminal counts as that terminal.
- Firefox, which offers no way to read its current tab.
- Changing data on one device from another.

## What you will see

### 1. Timeline

A Timeline tab in Reports, for one day at a time:

```
Wed, Dec 23            9 AM      10 AM     11 AM     12 PM
Claude      1h 36m     ████████░░░░░░░░░░░░░░░░████████
Chrome      1h 00m     ░░░░░░░░███████░░░░░░███░░░░░░░░
  Code review  42m     ░░░░░░░░███████░░░░░░░░░░░░░░░░░
  Mail         18m     ░░░░░░░░░░░░░░░░░░░░░███░░░░░░░░
iTerm2         36m     ░░░░░░░░░░░░░░░██████░░░░░░░░░░░
```

- The top line sums up the day: `Both Macs 7h 40m. Personal 2h 10m, Work 5h 30m. First used 8:52 AM, last 10:10 PM.` Before sync exists it shows this Mac.
- Hover a block to see its app, start, end and length. Zoom to see short visits.
- The same day as a list, in order, below the chart.
- Empty space means idle, asleep or locked.
- Calls and videos count, although you don't touch the Mac: time goes on while the app in front keeps the display awake. Today it stops after 60 seconds.
- It starts on the day it is installed. Earlier days have no visit times.

### 2. Websites

- A Websites tab in Reports: time per activity, then per site, then per link.
- An **activity** is a name for a group of links. TrackApp knows a few and you can add your own:

| Links | Activity | Category |
|---|---|---|
| GitLab merge requests and GitHub pull requests, on any host | Code review | Coding |
| Gmail and Outlook on the web | Mail | Communication |
| `localhost` | Local development | Coding |
| Anything else | The site's name | Browsing |

- Add one from the Websites list: pick a site, optionally the text its links contain, a name and a category.
- Categories and goals use the activity. An hour of code review in Chrome counts toward a Coding goal.
- Off until you turn it on in Settings, per browser. macOS then asks once for each browser.
- Works in Safari, Chrome, Arc, Brave and Dia, and in Edge and Vivaldi.

### 3. Sync between Macs

- Settings, "Sync": paste a Notion token, choose the page, and name this Mac.
- Reports, the timeline and the summary get a device filter: All, or one device.
- The timer's main number is today's time in the app on all devices. Hover it to see the split. "This session" is this Mac only.
- App limits and goals use the combined time.
- Two totals differ when devices overlap. **Time per app** adds up. **Screen time** counts overlapping minutes once, so 10 minutes on two devices at once is 10.
- Settings shows the last sync and any error. Without internet everything keeps working, with the last known numbers of the other devices.

## Approaches

### Where shared data lives

- **Notion (chosen).** Free, reachable from every device, and readable in Notion itself. Needs a token on each device and depends on Notion's API.
- **Synced folder.** Least code, but needs the same cloud account on a work Mac, and is awkward on phones.
- **Direct connection over Tailscale.** No third party, but devices must be awake at the same time.

### Reading the current tab

- **Ask the browser with Apple Events (chosen).** No extension. One macOS prompt per browser. Gaze, the owner's other app, already does this and has tests for it.
- **Browser extension.** Instant and works in Firefox, but must be installed and kept up to date in every browser.
- **Accessibility.** Needs a much wider permission.

## Privacy

- Links stay on the Mac. They are saved without the part after `?` or `#`, which can hold searches and tokens.
- Notion receives app names, site names, activity names and times. Never links.
- Private windows are skipped in Chrome, Arc, Brave, Edge and Vivaldi. **Safari and Dia do not report private windows**, so Settings says so next to them.
- The token is stored in the Keychain. It can reach only the Notion page that is shared with it.
- Employers may have rules about where work data is stored. Settings can leave this device's websites out of the sync.

## For the builder

### Visits

- A visit is an app, a start, an end and, for browsers, a link. A new one starts when the app or link changes, after idle, after sleep, and at midnight.
- One file per day in `visits/yyyy-MM-dd.json`, next to `usage.json`. Times are seconds since 1970. Only today's file is rewritten, together with the 30-second save. Handle a damaged file as `DataStore` does.
- `usage.json` stays the source for app totals. Website totals come from visits.
- "Reset Today's Stats" clears today's visits too.
- Views join neighbouring visits that are too short to draw. Saved data keeps them.

### Calls and videos

- When there is no input, check whether the app in front holds a macOS "keep the display awake" request (`IOPMCopyAssertionsByProcess`, no permission needed). Ignore requests from other apps, so a keep-awake tool does not count as use.

### Current tab

- Follow Gaze's `WebsitePollState`: ask when a browser comes to the front and every 5 seconds while it stays there, never while idle. One serial background queue, a 2-second limit, and no new request while one is running.
- Chrome-based browsers: `URL of active tab of front window`, and its `mode` where the browser offers it. Safari: `URL of front document`.
- A new link takes up to 5 seconds to notice.
- `Info.plist` needs `NSAppleEventsUsageDescription`.
- `build.sh` signs with the Mac's own signing certificate when there is one. With today's ad-hoc signature macOS can forget permissions and Keychain access after every update.

### Notion

- TrackApp creates two tables in the chosen page:
  - **TrackApp Usage:** one row per day, device and app or activity, for reading in Notion. Columns: Key, Day, Device, Type, App, Activity, Category, Minutes, Hours. Activities have the type "Website" and are part of their browser's row, so filter on "App" before adding up. TrackApp never reads this table.
  - **TrackApp Days:** one row per day and device, with apps, hours and visits as compressed text. This is all that other devices read, so fetching a day is one row. A simulated day with 4,000 visits fits in a quarter of what Notion allows.
- Each device writes only its own rows, so there are no conflicts. A row is found by its key: day, device ID and app ID. The device ID is a hash of the Mac's hardware ID, so a fresh install finds its old rows.
- Before creating a row, look it up by key. That prevents duplicates after a lost reply.
- Every 2.5 minutes, and when Reports opens: fetch rows of other devices edited since the last sync into a local copy, then send changed rows. All views read the local copy. Both Macs together are then at most about 5 minutes behind.
- Stay below 3 requests a second. On "too many requests", wait as long as Notion says. After a failure, try again at the next sync.
- The first sync uploads all saved days in the background.
- No new dependencies: `URLSession` and the Keychain API are enough.

### Tests

Visits across idle, calls, sleep and midnight; a damaged visits file; links without query and fragment; activity rules; private windows; overlapping devices in both totals; sync with a fake Notion: no duplicates after a lost reply, offline, too many requests, and a fresh install that finds its old rows.

## Order of work

Each phase is one pull request and leaves a working app.

1. **Timeline.** First, because visit times cannot be recovered later.
2. **Websites.** Second, for the same reason.
3. **Notion sync** and combined totals.

## Later: phone and tablet

Now planned in `2026-12-23-phone-and-tablet-design.md`. The owner wants an app there with the same feel as TrackApp on the Mac. What the research found, so it does not have to be repeated:

- **Ready for it:** tables use "Device", not "Mac". Apps have a different ID on each system, so a list that links them is needed.
- **Android:** an app can read usage after the user allows "usage access". The system keeps details for a few days only. ActivityWatch already records Android usage and could be imported.
- **iPhone:** apps cannot send Screen Time data anywhere, apart from a restricted option for the EU. With "Share Across Devices" on, a Mac with the same Apple Account holds a copy, which other tools read. The format is not documented, and the data can arrive hours late.
- **Installing on an iPhone for free:** the app stops after 7 days, so a scheduled job on the Mac would reinstall it.

## Decisions made while writing

These were not discussed, so please check them:

- Full links stay on the Mac. Notion gets only sites and activities.
- An activity decides the category, so code review counts as Coding, not Browsing.
- Website tracking is off until you turn it on.
- Safari and Chrome-based browsers only, no Firefox.
- Calls and videos count as use while their app is in front.
- "Screen time" counts overlapping minutes once, while time per app adds up.
