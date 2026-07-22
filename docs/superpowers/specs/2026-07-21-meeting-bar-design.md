# Meeting Bar — Design Spec

**Date:** 2026-07-21
**Status:** Approved design, pre-implementation

## Summary

A native macOS menu bar app that shows the user's next accepted Zoom meeting as
`Title · countdown`. Clicking the menu bar item opens a dropdown with a **Join Zoom**
button for the next meeting plus a short list of the next few Zoom meetings today.
Non-Zoom and non-eligible calendar events never appear.

## Goals

- Surface the single next eligible meeting at a glance in the macOS menu bar.
- One-click join into Zoom from the dropdown.
- Show nothing meeting-related when no eligible meeting is within 6 hours.
- Keep the app native, lightweight, and always-on with negligible footprint.

## Non-Goals (YAGNI)

- No support for Google Meet, Teams, Webex, or other providers (Zoom only).
- No multi-account support (single Google account).
- No calendar writing/editing — read-only.
- No notifications/alerts in v1 (menu bar display only).
- No cross-platform support (macOS only).

## Tech Stack

- **Language/UI:** Swift, SwiftUI `MenuBarExtra` (macOS 13+).
- **Calendar source:** Google Calendar API (direct), read-only scope
  `https://www.googleapis.com/auth/calendar.readonly`.
- **Auth:** OAuth 2.0 with **PKCE + loopback redirect** (`http://127.0.0.1:<port>`)
  via `ASWebAuthenticationSession`. No client secret embedded.
- **Token storage:** macOS Keychain (access + refresh token). Silent refresh.
- **Build:** Xcode (already installed).

## Event Eligibility (the filter)

An event is eligible only if **all** of these hold:

1. **Has a Zoom link** (see Zoom Link Extraction).
2. **User has accepted** — the user's attendee `responseStatus == "accepted"`.
   (Events with `needsAction`, `tentative`, or `declined` are excluded.)
3. **Not an all-day event** — event has a dateTime start, not a date-only start.
4. **On the primary calendar only** — fetched from the user's primary calendar;
   other subscribed/shared calendars are ignored.

Additionally, the event must **start within the next 6 hours** (look-ahead window),
and must not have already ended.

Eligible events are sorted by start time ascending. The first is "next meeting."

## Zoom Link Extraction

There is no single canonical field. Resolve a Zoom URL by checking, in order,
and returning the first match:

1. `conferenceData.entryPoints[]` where `uri` matches the Zoom pattern.
2. `location` field.
3. `description` field.

**Zoom URL pattern:** `https://[a-z0-9.-]*zoom\.us/(j|my|w)/[^\s"'<>]+`
(case-insensitive). This covers standard join links (`/j/`), personal rooms
(`/my/`), and webinar links (`/w/`).

If no match is found, the event has no Zoom link and is not eligible.

## Menu Bar Behavior

- **Eligible meeting present:** label shows `Title · countdown`.
  - Long titles are truncated to a sensible max width.
  - Countdown format: `2h 5m` when ≥ 1h out, `12m` when < 1h, `now` at/after start.
  - A meeting in progress shows `Title · now` and stays visible (with Join active)
    until its end time, after which it drops off.
- **No eligible meeting within 6h:** a faint/dimmed icon only, no text. Clicking it
  still opens the dropdown (for status, re-auth, refresh, quit). No meeting
  information is shown in the idle state.
- **Timers:**
  - Poll timer: refresh from the API every 60s.
  - Tick timer: re-render the countdown every 1s from cached data (no API call).
  - Refresh on wake from sleep.

## Dropdown (click action)

- **Next meeting block:** title, start time, big **Join Zoom** button
  (opens the Zoom URL via the default handler).
- **Upcoming list:** the next few eligible Zoom meetings within the 6h window
  (title + time), each joinable.
- **Utility items:** manual **Refresh**, connection/auth status, **Re-authenticate**
  (when needed), **Quit**.

## Error & Edge States

- **Not authenticated / token invalid:** menu bar shows a small ⚠ handle; dropdown
  explains and offers **Re-authenticate**.
- **Offline / API error:** keep showing last known cached meeting if still within its
  window; dropdown surfaces a non-blocking error note; retry on next poll.
- **Token refresh:** attempted silently before each fetch when access token is
  near/after expiry; only prompts re-auth if the refresh token is rejected.

## Architecture (components)

1. **`AuthManager`** — PKCE OAuth flow, Keychain persistence, silent refresh.
   Interface: `currentAccessToken() async throws -> String`, `authenticate() async throws`,
   `signOut()`. Depends on: `ASWebAuthenticationSession`, Keychain.
2. **`CalendarClient`** — fetches upcoming primary-calendar events.
   Interface: `fetchUpcoming(within: TimeInterval) async throws -> [RawEvent]`.
   Uses `singleEvents=true`, `orderBy=startTime`, `timeMin=now`. Depends on: `AuthManager`.
3. **`ZoomLinkExtractor`** — pure function `zoomURL(for: RawEvent) -> URL?`.
   No dependencies. Fully unit-testable.
4. **`MeetingFilter`** — pure function `eligible(_ events: [RawEvent], now: Date,
   window: TimeInterval) -> [Meeting]`. Applies the 4 rules + 6h window + sort.
   Uses `ZoomLinkExtractor`. No side effects. Fully unit-testable.
5. **`MenuBarViewModel` + `MenuBarExtra` view** — owns the two timers, calls
   `CalendarClient`, runs `MeetingFilter`, exposes label text + dropdown state.

## Data Flow

```
poll timer (60s)
  -> CalendarClient.fetchUpcoming(within: 6h)   [uses AuthManager token]
  -> MeetingFilter.eligible(...)                 [uses ZoomLinkExtractor]
  -> [Meeting] (sorted)
  -> MenuBarViewModel
  -> menu bar label (Title · countdown) + dropdown

tick timer (1s) -> re-render countdown from cached next Meeting (no API)
```

## Testing Strategy

- **`ZoomLinkExtractor`** — unit tests: zoom in conferenceData, in location, in
  description; non-zoom links (Meet/Teams) rejected; personal room `/my/`, webinar
  `/w/`, and standard `/j/` accepted; no-link returns nil.
- **`MeetingFilter`** — unit tests with fixture events: declined/needsAction excluded,
  all-day excluded, outside-6h excluded, already-ended excluded, non-primary excluded,
  correct ascending sort, in-progress kept until end.
- **`AuthManager` / `CalendarClient`** — protocol-based mocks: token refresh path,
  expired-refresh-token → re-auth prompt, fake API JSON → parsed `RawEvent`s.

## Open Risks

- Zoom detection is heuristic; unusual invite formats may miss. Mitigated by checking
  three fields and covering the common URL shapes.
- Google OAuth consent screen kept in **Testing** mode with the user's own account as
  a test user — no Google verification review needed for personal use.
