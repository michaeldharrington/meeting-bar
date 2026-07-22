# Meeting Bar — Design Spec

**Date:** 2026-07-21 (revised 2026-07-22: pivoted calendar source from Google Calendar API to EventKit)
**Status:** Approved design, in implementation

## Summary

A native macOS menu bar app that shows the user's next accepted Zoom meeting as
`Title · countdown`. Clicking the menu bar item opens a dropdown with a **Join Zoom**
button for the next meeting plus a short list of the next few Zoom meetings today.
Non-Zoom and non-eligible calendar events never appear.

The app reads events from the local **macOS Calendar (EventKit)** — whatever accounts
are configured in Calendar.app. This avoids Google Cloud/OAuth entirely, which matters
because the user's work calendar is on a managed Google Workspace domain that blocks
unverified third-party OAuth apps.

## Goals

- Surface the single next eligible meeting at a glance in the macOS menu bar.
- One-click join into Zoom from the dropdown.
- Show nothing meeting-related when no eligible meeting is within 6 hours.
- Keep the app native, lightweight, always-on, and buildable/runnable without Xcode.

## Non-Goals (YAGNI)

- No Google Meet, Teams, Webex, or other providers (Zoom only).
- No calendar writing/editing — read-only.
- No notifications/alerts in v1 (menu bar display only).
- No per-calendar selection UI in v1 (scan all calendars).
- No cross-platform support (macOS only).

## Tech Stack

- **Language/UI:** Swift, SwiftUI `MenuBarExtra` (macOS 14+).
- **Calendar source:** **EventKit** (`EKEventStore`), reading all calendars in Calendar.app.
- **Permission:** `requestFullAccessToEvents` (macOS 14+). Usage description
  (`NSCalendarsFullAccessUsageDescription`) is embedded into the executable via a linker
  `-sectcreate __TEXT __info_plist` flag, so the TCC prompt works from a plain SwiftPM
  binary run with `swift run` — no Xcode, no `.app` bundle required.
- **Dock-less:** `NSApp.setActivationPolicy(.accessory)`.
- **Build:** Two SwiftPM packages, `swift build` / `swift run` / `swift test`.

## Event Eligibility (the filter)

An event is eligible only if **all** hold:

1. **Has a Zoom link** (see Zoom Link Extraction).
2. **User has accepted** — resolved by the source adapter: the current user's EventKit
   participant status is `.accepted`, OR the event has no attendees (self-organized →
   treated as accepted).
3. **Not an all-day event** — `EKEvent.isAllDay == false`.
4. **Starts within the next 6 hours** and **has not ended** (`end > now`, `start < now + 6h`).

All calendars in Calendar.app are scanned. Eligible events are sorted by start time
ascending; the first is "next meeting."

## Zoom Link Extraction

No single canonical field. The source-neutral `CalendarEvent` carries `conferenceURLs`
(from `EKEvent.url`), `location`, and `notes`. Resolve a Zoom URL by checking, in order,
returning the first match:

1. `conferenceURLs[]`
2. `location`
3. `notes`

**Zoom URL pattern:** `https://[a-z0-9.-]*zoom\.us/(?:j|my|w)/[^\s"'<>]+`
(case-insensitive) — covers join (`/j/`), personal room (`/my/`), and webinar (`/w/`) links.

## Menu Bar Behavior

- **Eligible meeting present:** label shows `Title · countdown`.
  - Countdown: `2h 5m` (≥1h), `12m` (<1h), `now` (<1min or in progress).
  - In-progress meetings stay visible (Join active) until their end time.
- **No eligible meeting within 6h:** a faint `calendar` icon only, no text. Clicking it
  still opens the dropdown (status, refresh, quit).
- **Timers:** poll EventKit every 60s; re-render the countdown every 1s from cached data.

## Dropdown (click action)

- **Access not granted:** an **Enable Calendar Access** button (`.notDetermined`), or a
  "enable in System Settings" hint (`.denied`/`.restricted`).
- **Access granted, meeting present:** title, start time, big **Join Zoom** button; plus a
  **Later today** list of the remaining eligible meetings (title + time), each joinable.
- **Access granted, none eligible:** "No Zoom meetings in the next 6 hours."
- **Always:** manual **Refresh**, error text when present, **Quit**.

## Architecture (components)

1. **`CalendarEvent`** (Core) — source-neutral event: `id`, `title`, `start`, `end`,
   `isAllDay`, `location`, `notes`, `conferenceURLs`, `isAccepted`. Both any future source
   and EventKit map into it.
2. **`ZoomLinkExtractor`** (Core) — pure `zoomURL(for: CalendarEvent) -> URL?`. Unit-tested.
3. **`Meeting`** (Core) — eligible-meeting output: `id`, `title`, `start`, `end`, `zoomURL`.
4. **`MeetingFilter`** (Core) — pure `eligible(_ events: [CalendarEvent], now:, window:) ->
   [Meeting]`. Applies the 4 rules + 6h window + sort. Unit-tested.
5. **`Countdown`** (Core) — pure countdown label formatting. Unit-tested.
6. **`EventKitClient`** (App) — requests EventKit access, publishes authorization status,
   fetches events within the window across all calendars, and maps each `EKEvent` into a
   `CalendarEvent` (including resolving accepted-status from the current-user participant).
7. **`MenuBarViewModel`** (App) — owns the two timers, calls the injected fetch closure,
   exposes label + dropdown state. Unit-tested.
8. **`MeetingBarApp` + `DropdownView`** (App) — `MenuBarExtra` scene + `AppDelegate`
   (`.accessory` policy); drives the access flow and UI.

## Data Flow

```
poll timer (60s)
  -> EventKitClient.fetchUpcoming(now, window: 6h)   [EKEventStore.events(matching:)]
  -> [EKEvent] -> map to [CalendarEvent] (resolve isAccepted, isAllDay, links)
  -> MeetingFilter.eligible(...)                      [uses ZoomLinkExtractor]
  -> [Meeting] (sorted)
  -> MenuBarViewModel
  -> menu bar label (Title · countdown) + dropdown

tick timer (1s) -> re-render countdown from cached next Meeting (no fetch)
```

## Testing Strategy

- **`ZoomLinkExtractor`** — unit tests over `CalendarEvent`: zoom in conferenceURLs / location
  / notes; non-zoom rejected; `/my/`, `/w/`, `/j/` accepted; no-link → nil.
- **`MeetingFilter`** — unit tests: not-accepted excluded, all-day excluded, outside-6h
  excluded, ended excluded, ascending sort, in-progress kept.
- **`Countdown`** — unit tests for the three formats.
- **`MenuBarViewModel`** — label + idle state via injected meetings.
- **`EventKitClient.adapt`** — thin EKEvent→CalendarEvent mapping; not unit-tested (EKEvent
  can't be constructed without a store); kept small and obvious. The logic it feeds
  (extractor + filter) is fully covered on `CalendarEvent`.

## Open Risks

- Zoom detection is heuristic across three fields; unusual invites may miss.
- TCC from a bundle-less `swift run` binary relies on the embedded `__info_plist` section;
  if the permission prompt fails to appear, the fallback is to wrap the binary in a minimal
  `.app` bundle via a shell script (no Xcode).
- Requires the user's calendars to be present in macOS Calendar.app (Internet Accounts).

## Superseded

The original design used the Google Calendar API directly (OAuth 2.0 PKCE + loopback,
Keychain token storage, `RawEvent` JSON models). This was dropped on 2026-07-22 because the
user's managed Workspace domain blocks unverified third-party OAuth apps. The pure logic
(Zoom extraction, filter, countdown, ViewModel, menu bar UI) carried over unchanged except
for operating on `CalendarEvent` instead of the Google `RawEvent` shape.
