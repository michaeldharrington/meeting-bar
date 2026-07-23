# Meeting Bar

A tiny macOS menu bar app that shows your **next Zoom meeting** and gives you a one-click **Join** button.

It reads your local macOS Calendar, ignores everything that isn't a real Zoom meeting, and stays out of your way when you have nothing coming up.

```
 ┌─────────────────────────────┐
 │ 📅  Design Review · 12m      │   ← menu bar
 └─────────────────────────────┘
        ▼ (click)
 ┌─────────────────────────────┐
 │ Design Review               │
 │ 2:00 PM                      │
 │ [ Join Zoom ]                │
 │ ── Later today ──           │
 │ Standup           4:30 PM   │
 │ ─────────────────           │
 │ Refresh            Quit      │
 └─────────────────────────────┘
```

## What it shows

The menu bar displays your next eligible meeting as `Title · countdown` (e.g. `Design Review · 12m`). Click it for a **Join Zoom** button and a list of the rest of today's Zoom meetings.

A meeting is shown only if **all** of these are true:

- It has a **Zoom link** (in the event's URL, location, or notes).
- You've **accepted** it (or you're the organizer).
- It's **not** an all-day event.
- It **starts within the next 6 hours** (and hasn't ended yet).

When nothing qualifies, the menu bar shows only a faint calendar icon — no clutter.

## How it works

Meeting Bar reads events straight from **macOS Calendar via EventKit**. Whatever accounts you've added in Calendar.app (Google, iCloud, Exchange, …) are visible to it.

- **No account setup, no API keys, no OAuth.** Nothing to configure.
- **Nothing leaves your Mac.** There are no network calls; calendar data is read locally and never logged or stored.
- The only thing it opens is the matched `zoom.us` meeting URL, when you click Join.

> Because it uses the calendar already synced to your Mac, it works even on managed/corporate Google Workspace accounts that block third-party API apps.

## Requirements

- **macOS 14 (Sonoma) or later**
- **Swift 5.9+** toolchain — install Xcode, or the Xcode Command Line Tools (`xcode-select --install`)
- Your calendar(s) added to **Calendar.app** (System Settings → Internet Accounts)

## Run it

```bash
git clone <your-repo-url> meeting-bar
cd meeting-bar/MeetingBar
swift run
```

A calendar icon appears in your menu bar (there's no Dock icon — it's a menu-bar-only app). Click it → **Enable Calendar Access** → approve the macOS permission prompt. Done.

To stop it, open the dropdown and choose **Quit**.

## Project layout

Two Swift packages:

| Package | What it is |
|---|---|
| `MeetingBarCore/` | Pure, dependency-free logic: the Zoom-link detector, the eligibility filter, the countdown formatter, and the source-neutral `CalendarEvent` model. Fully unit-tested. |
| `MeetingBar/` | The app: `EventKitClient` (reads Calendar), `MenuBarViewModel` (timers + state), and the SwiftUI `MenuBarExtra` UI. |

The design spec and implementation plan live in [`docs/`](docs/).

## Tests

```bash
cd MeetingBarCore && swift test   # core logic
cd MeetingBar && swift test       # view model
```

## Limitations

- **Zoom only.** Google Meet, Teams, Webex, etc. are ignored by design.
- **Runs from source.** It launches via `swift run`; there's no signed, notarized `.app` bundle. If you want a double-clickable app in `/Applications`, you'd wrap the built binary in a minimal `.app` (a small shell script — no Xcode needed).
- **Read-only.** It never modifies your calendar.
- A meeting only appears if it's visible in Calendar.app.

## License

[MIT](LICENSE) © 2026 Michael Harrington
