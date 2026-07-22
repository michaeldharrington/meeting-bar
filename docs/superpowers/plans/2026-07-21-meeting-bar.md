# Meeting Bar Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A native macOS menu bar app that shows the next accepted Zoom meeting on the primary Google Calendar as `Title · countdown`, with a dropdown to join.

**Architecture:** Split into two units. `MeetingBarCore` is a pure Swift package (models, Zoom-link extraction, eligibility filter, countdown formatting, PKCE crypto, token-refresh logic) fully testable via `swift test`. `MeetingBar` is a thin Xcode SwiftUI menu bar app target that depends on the core package and adds the OAuth browser flow, Keychain, networking, timers, and `MenuBarExtra` UI.

**Tech Stack:** Swift, SwiftUI `MenuBarExtra` (macOS 13+), Swift Package Manager + XCTest, CryptoKit, `ASWebAuthenticationSession`, Google Calendar API v3, macOS Keychain.

---

## File Structure

**Package `MeetingBarCore/` (command-line testable):**
- `Package.swift` — package manifest, one library target + test target.
- `Sources/MeetingBarCore/RawEvent.swift` — Codable models for the Google events.list response.
- `Sources/MeetingBarCore/ZoomLinkExtractor.swift` — event → Zoom `URL?`.
- `Sources/MeetingBarCore/Meeting.swift` — eligible-meeting output type.
- `Sources/MeetingBarCore/MeetingFilter.swift` — apply the 4 rules + 6h window + sort.
- `Sources/MeetingBarCore/Countdown.swift` — format a time interval as `2h 5m` / `12m` / `now`.
- `Sources/MeetingBarCore/PKCE.swift` — code verifier/challenge + token-refresh decision.
- `Tests/MeetingBarCoreTests/*.swift` — one test file per source unit above.

**Xcode app target `MeetingBar/` (built + verified in Xcode):**
- `MeetingBarApp.swift` — `@main`, `MenuBarExtra` scene, wires ViewModel to UI.
- `MenuBarViewModel.swift` — owns timers, calls `CalendarClient`, exposes label + dropdown state.
- `CalendarClient.swift` — builds the API request, decodes `[RawEvent]`.
- `AuthManager.swift` — PKCE OAuth via `ASWebAuthenticationSession`, uses `TokenStore`.
- `TokenStore.swift` — `TokenStore` protocol + `KeychainTokenStore`.
- `Config.swift` — OAuth client ID constant.
- `Info.plist` — `LSUIElement = YES` (menu-bar-only, no Dock icon).

---

## Task 1: Google Cloud OAuth client (manual prerequisite)

No code. Do this in a browser; it produces the client ID the app needs. ~10 minutes.

- [ ] **Step 1: Create/select a Google Cloud project**

Go to https://console.cloud.google.com/ → project picker (top bar) → **New Project** → name it `meeting-bar` → Create → select it.

- [ ] **Step 2: Enable the Google Calendar API**

Go to https://console.cloud.google.com/apis/library/calendar-json.googleapis.com → **Enable**.

- [ ] **Step 3: Configure the OAuth consent screen**

APIs & Services → **OAuth consent screen** → User type **External** → Create.
Fill App name `Meeting Bar`, your email for support + developer contact → Save and Continue.
On **Scopes**: Add `https://www.googleapis.com/auth/calendar.readonly` → Save and Continue.
On **Test users**: add your own Google address (`me@michaeldharrington.com`) → Save.
Leave publishing status as **Testing** (no verification review needed for personal use).

- [ ] **Step 4: Create an OAuth client ID (Desktop app)**

APIs & Services → **Credentials** → Create Credentials → **OAuth client ID** → Application type **Desktop app** → name `meeting-bar-desktop` → Create.
Copy the **Client ID** (looks like `1234-abc.apps.googleusercontent.com`). A desktop client uses PKCE and needs no secret at runtime.

- [ ] **Step 5: Record the client ID for later**

Keep the client ID handy — it goes into `Config.swift` in Task 13. Do not commit it to a public repo.

---

## Task 2: Scaffold the core Swift package

**Files:**
- Create: `MeetingBarCore/Package.swift`
- Create: `MeetingBarCore/Sources/MeetingBarCore/Placeholder.swift`
- Create: `MeetingBarCore/Tests/MeetingBarCoreTests/SmokeTests.swift`

- [ ] **Step 1: Create the package manifest**

Create `MeetingBarCore/Package.swift`:

```swift
// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MeetingBarCore",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "MeetingBarCore", targets: ["MeetingBarCore"]),
    ],
    targets: [
        .target(name: "MeetingBarCore"),
        .testTarget(name: "MeetingBarCoreTests", dependencies: ["MeetingBarCore"]),
    ]
)
```

- [ ] **Step 2: Add a placeholder source so the target compiles**

Create `MeetingBarCore/Sources/MeetingBarCore/Placeholder.swift`:

```swift
enum MeetingBarCore {}
```

- [ ] **Step 3: Add a smoke test**

Create `MeetingBarCore/Tests/MeetingBarCoreTests/SmokeTests.swift`:

```swift
import XCTest
@testable import MeetingBarCore

final class SmokeTests: XCTestCase {
    func testPackageBuilds() {
        XCTAssertTrue(true)
    }
}
```

- [ ] **Step 4: Build and test**

Run: `cd MeetingBarCore && swift test`
Expected: builds, `1 test` passes.

- [ ] **Step 5: Commit**

```bash
git add MeetingBarCore
git commit -m "chore: scaffold MeetingBarCore package"
```

---

## Task 3: RawEvent model + JSON decoding (TDD)

**Files:**
- Create: `MeetingBarCore/Sources/MeetingBarCore/RawEvent.swift`
- Create: `MeetingBarCore/Tests/MeetingBarCoreTests/RawEventTests.swift`

- [ ] **Step 1: Write the failing test**

Create `MeetingBarCore/Tests/MeetingBarCoreTests/RawEventTests.swift`:

```swift
import XCTest
@testable import MeetingBarCore

final class RawEventTests: XCTestCase {
    let json = """
    {
      "items": [
        {
          "id": "abc",
          "summary": "Design Review",
          "status": "confirmed",
          "start": { "dateTime": "2026-07-21T14:00:00-07:00" },
          "end": { "dateTime": "2026-07-21T15:00:00-07:00" },
          "location": "https://acme.zoom.us/j/123",
          "description": "notes",
          "conferenceData": {
            "entryPoints": [
              { "entryPointType": "video", "uri": "https://acme.zoom.us/j/999" }
            ]
          },
          "attendees": [ { "self": true, "responseStatus": "accepted" } ]
        },
        {
          "id": "allday",
          "summary": "Vacation",
          "start": { "date": "2026-07-22" },
          "end": { "date": "2026-07-23" }
        }
      ]
    }
    """.data(using: .utf8)!

    func testDecodesEventsList() throws {
        let list = try JSONDecoder().decode(RawEventList.self, from: json)
        XCTAssertEqual(list.items.count, 2)

        let first = list.items[0]
        XCTAssertEqual(first.id, "abc")
        XCTAssertEqual(first.summary, "Design Review")
        XCTAssertEqual(first.start.dateTime?.description.isEmpty, false)
        XCTAssertNil(first.start.date)
        XCTAssertEqual(first.location, "https://acme.zoom.us/j/123")
        XCTAssertEqual(first.conferenceData?.entryPoints?.first?.uri, "https://acme.zoom.us/j/999")
        XCTAssertEqual(first.attendees?.first?.responseStatus, "accepted")
        XCTAssertEqual(first.attendees?.first?.isSelf, true)

        let second = list.items[1]
        XCTAssertNil(second.start.dateTime)
        XCTAssertEqual(second.start.date, "2026-07-22")
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd MeetingBarCore && swift test --filter RawEventTests`
Expected: FAIL — `RawEventList` not defined.

- [ ] **Step 3: Write the model**

Create `MeetingBarCore/Sources/MeetingBarCore/RawEvent.swift`:

```swift
import Foundation

public struct RawEventList: Decodable {
    public let items: [RawEvent]
}

public struct RawEvent: Decodable {
    public let id: String
    public let summary: String?
    public let status: String?
    public let start: EventDate
    public let end: EventDate
    public let location: String?
    public let description: String?
    public let conferenceData: ConferenceData?
    public let attendees: [Attendee]?
}

public struct EventDate: Decodable {
    /// RFC3339 timestamp for timed events; nil for all-day events.
    public let dateTime: Date?
    /// "YYYY-MM-DD" for all-day events; nil for timed events.
    public let date: String?
}

public struct ConferenceData: Decodable {
    public let entryPoints: [EntryPoint]?
}

public struct EntryPoint: Decodable {
    public let entryPointType: String?
    public let uri: String?
}

public struct Attendee: Decodable {
    public let isSelf: Bool?
    public let responseStatus: String?

    enum CodingKeys: String, CodingKey {
        case isSelf = "self"
        case responseStatus
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd MeetingBarCore && swift test --filter RawEventTests`
Expected: PASS. (`Date` decodes because we set the decoder strategy in Task 9's client; here `dateTime` decodes via the default ISO parsing only if a strategy is set — so this test uses the default. If the date assertion fails, it is because no strategy is applied: change the test decoder to the one below.)

Note: to decode RFC3339 in the test, replace `JSONDecoder()` in the test with:

```swift
let decoder = JSONDecoder()
decoder.dateDecodingStrategy = .iso8601
let list = try decoder.decode(RawEventList.self, from: json)
```

Apply that change to the test, re-run, expect PASS.

- [ ] **Step 5: Commit**

```bash
git add MeetingBarCore
git commit -m "feat: decode Google Calendar events.list into RawEvent"
```

---

## Task 4: ZoomLinkExtractor (TDD)

**Files:**
- Create: `MeetingBarCore/Sources/MeetingBarCore/ZoomLinkExtractor.swift`
- Create: `MeetingBarCore/Tests/MeetingBarCoreTests/ZoomLinkExtractorTests.swift`

- [ ] **Step 1: Write the failing test**

Create `MeetingBarCore/Tests/MeetingBarCoreTests/ZoomLinkExtractorTests.swift`:

```swift
import XCTest
@testable import MeetingBarCore

final class ZoomLinkExtractorTests: XCTestCase {
    private func event(location: String? = nil,
                       description: String? = nil,
                       conferenceURI: String? = nil) -> RawEvent {
        RawEvent(
            id: "x", summary: "Meeting", status: "confirmed",
            start: EventDate(dateTime: Date(), date: nil),
            end: EventDate(dateTime: Date(), date: nil),
            location: location, description: description,
            conferenceData: conferenceURI.map {
                ConferenceData(entryPoints: [EntryPoint(entryPointType: "video", uri: $0)])
            },
            attendees: nil
        )
    }

    func testPrefersConferenceData() {
        let e = event(location: "https://acme.zoom.us/j/111",
                      conferenceURI: "https://acme.zoom.us/j/222")
        XCTAssertEqual(ZoomLinkExtractor.zoomURL(for: e)?.absoluteString, "https://acme.zoom.us/j/222")
    }

    func testFallsBackToLocation() {
        let e = event(location: "https://acme.zoom.us/j/111")
        XCTAssertEqual(ZoomLinkExtractor.zoomURL(for: e)?.absoluteString, "https://acme.zoom.us/j/111")
    }

    func testFallsBackToDescription() {
        let e = event(description: "Join here: https://acme.zoom.us/j/333?pwd=abc please")
        XCTAssertEqual(ZoomLinkExtractor.zoomURL(for: e)?.absoluteString, "https://acme.zoom.us/j/333?pwd=abc")
    }

    func testAcceptsPersonalAndWebinarLinks() {
        XCTAssertNotNil(ZoomLinkExtractor.zoomURL(for: event(location: "https://zoom.us/my/michael")))
        XCTAssertNotNil(ZoomLinkExtractor.zoomURL(for: event(location: "https://acme.zoom.us/w/444")))
    }

    func testRejectsNonZoom() {
        XCTAssertNil(ZoomLinkExtractor.zoomURL(for: event(location: "https://meet.google.com/abc-defg-hij")))
        XCTAssertNil(ZoomLinkExtractor.zoomURL(for: event(description: "no link here")))
        XCTAssertNil(ZoomLinkExtractor.zoomURL(for: event()))
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd MeetingBarCore && swift test --filter ZoomLinkExtractorTests`
Expected: FAIL — `ZoomLinkExtractor` not defined.

- [ ] **Step 3: Write the extractor**

Create `MeetingBarCore/Sources/MeetingBarCore/ZoomLinkExtractor.swift`:

```swift
import Foundation

public enum ZoomLinkExtractor {
    /// Matches Zoom join (/j/), personal room (/my/), and webinar (/w/) links.
    private static let pattern = #"https://[a-z0-9.-]*zoom\.us/(?:j|my|w)/[^\s"'<>]+"#

    public static func zoomURL(for event: RawEvent) -> URL? {
        // 1. Structured conference data (video entry points first).
        if let entryPoints = event.conferenceData?.entryPoints {
            for point in entryPoints {
                if let uri = point.uri, let url = firstMatch(in: uri) {
                    return url
                }
            }
        }
        // 2. Location field.
        if let location = event.location, let url = firstMatch(in: location) {
            return url
        }
        // 3. Description field.
        if let description = event.description, let url = firstMatch(in: description) {
            return url
        }
        return nil
    }

    private static func firstMatch(in text: String) -> URL? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let matchRange = Range(match.range, in: text) else { return nil }
        return URL(string: String(text[matchRange]))
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `cd MeetingBarCore && swift test --filter ZoomLinkExtractorTests`
Expected: PASS (5 tests).

- [ ] **Step 5: Commit**

```bash
git add MeetingBarCore
git commit -m "feat: extract Zoom links from conferenceData, location, description"
```

---

## Task 5: Meeting model + MeetingFilter (TDD)

**Files:**
- Create: `MeetingBarCore/Sources/MeetingBarCore/Meeting.swift`
- Create: `MeetingBarCore/Sources/MeetingBarCore/MeetingFilter.swift`
- Create: `MeetingBarCore/Tests/MeetingBarCoreTests/MeetingFilterTests.swift`

Eligibility rules (all must hold): has Zoom link; not all-day (`start.dateTime != nil`); user accepted (self-attendee `responseStatus == "accepted"`, OR no attendees list at all — a self-organized event counts as accepted); starts before `now + 6h`; has not ended (`end > now`). Result sorted by start ascending.

- [ ] **Step 1: Write the failing test**

Create `MeetingBarCore/Tests/MeetingBarCoreTests/MeetingFilterTests.swift`:

```swift
import XCTest
@testable import MeetingBarCore

final class MeetingFilterTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_000_000)
    let sixHours: TimeInterval = 6 * 3600

    private func event(id: String,
                       startOffset: TimeInterval,
                       endOffset: TimeInterval,
                       zoom: Bool = true,
                       allDay: Bool = false,
                       response: String? = "accepted",
                       hasAttendees: Bool = true) -> RawEvent {
        let start = allDay
            ? EventDate(dateTime: nil, date: "2026-07-22")
            : EventDate(dateTime: now.addingTimeInterval(startOffset), date: nil)
        let end = allDay
            ? EventDate(dateTime: nil, date: "2026-07-23")
            : EventDate(dateTime: now.addingTimeInterval(endOffset), date: nil)
        return RawEvent(
            id: id, summary: "M-\(id)", status: "confirmed",
            start: start, end: end,
            location: zoom ? "https://acme.zoom.us/j/\(id)" : "https://example.com",
            description: nil, conferenceData: nil,
            attendees: hasAttendees ? [Attendee(isSelf: true, responseStatus: response)] : nil
        )
    }

    func testKeepsAcceptedZoomWithinWindowSortedByStart() {
        let events = [
            event(id: "late", startOffset: 2 * 3600, endOffset: 3 * 3600),
            event(id: "soon", startOffset: 1 * 3600, endOffset: 2 * 3600),
        ]
        let result = MeetingFilter.eligible(events, now: now, window: sixHours)
        XCTAssertEqual(result.map { $0.id }, ["soon", "late"])
        XCTAssertEqual(result.first?.zoomURL.absoluteString, "https://acme.zoom.us/j/soon")
    }

    func testKeepsInProgressMeeting() {
        let events = [event(id: "live", startOffset: -600, endOffset: 1800)]
        XCTAssertEqual(MeetingFilter.eligible(events, now: now, window: sixHours).count, 1)
    }

    func testExcludesNonEligible() {
        let events = [
            event(id: "nozoom", startOffset: 3600, endOffset: 7200, zoom: false),
            event(id: "allday", startOffset: 0, endOffset: 0, allDay: true),
            event(id: "declined", startOffset: 3600, endOffset: 7200, response: "declined"),
            event(id: "needsAction", startOffset: 3600, endOffset: 7200, response: "needsAction"),
            event(id: "toofar", startOffset: 7 * 3600, endOffset: 8 * 3600),
            event(id: "ended", startOffset: -7200, endOffset: -3600),
        ]
        XCTAssertTrue(MeetingFilter.eligible(events, now: now, window: sixHours).isEmpty)
    }

    func testNoAttendeesCountsAsAccepted() {
        let events = [event(id: "solo", startOffset: 3600, endOffset: 7200, hasAttendees: false)]
        XCTAssertEqual(MeetingFilter.eligible(events, now: now, window: sixHours).count, 1)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd MeetingBarCore && swift test --filter MeetingFilterTests`
Expected: FAIL — `Meeting` / `MeetingFilter` not defined.

- [ ] **Step 3: Write the Meeting type**

Create `MeetingBarCore/Sources/MeetingBarCore/Meeting.swift`:

```swift
import Foundation

public struct Meeting: Equatable {
    public let id: String
    public let title: String
    public let start: Date
    public let end: Date
    public let zoomURL: URL

    public init(id: String, title: String, start: Date, end: Date, zoomURL: URL) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.zoomURL = zoomURL
    }
}
```

- [ ] **Step 4: Write the filter**

Create `MeetingBarCore/Sources/MeetingBarCore/MeetingFilter.swift`:

```swift
import Foundation

public enum MeetingFilter {
    public static func eligible(_ events: [RawEvent],
                                now: Date,
                                window: TimeInterval) -> [Meeting] {
        let cutoff = now.addingTimeInterval(window)

        return events.compactMap { event -> Meeting? in
            // Not all-day: must have timed start and end.
            guard let start = event.start.dateTime, let end = event.end.dateTime else { return nil }
            // Has a Zoom link.
            guard let zoomURL = ZoomLinkExtractor.zoomURL(for: event) else { return nil }
            // Accepted: self-attendee accepted, or no attendees (self-organized).
            guard isAccepted(event) else { return nil }
            // Not ended, and starts within the window.
            guard end > now, start < cutoff else { return nil }

            return Meeting(
                id: event.id,
                title: event.summary ?? "(no title)",
                start: start,
                end: end,
                zoomURL: zoomURL
            )
        }
        .sorted { $0.start < $1.start }
    }

    private static func isAccepted(_ event: RawEvent) -> Bool {
        guard let attendees = event.attendees, !attendees.isEmpty else { return true }
        if let selfAttendee = attendees.first(where: { $0.isSelf == true }) {
            return selfAttendee.responseStatus == "accepted"
        }
        return false
    }
}
```

- [ ] **Step 5: Run tests to verify they pass**

Run: `cd MeetingBarCore && swift test --filter MeetingFilterTests`
Expected: PASS (4 tests).

- [ ] **Step 6: Commit**

```bash
git add MeetingBarCore
git commit -m "feat: filter events to eligible Zoom meetings within 6h window"
```

---

## Task 6: Countdown formatting (TDD)

**Files:**
- Create: `MeetingBarCore/Sources/MeetingBarCore/Countdown.swift`
- Create: `MeetingBarCore/Tests/MeetingBarCoreTests/CountdownTests.swift`

- [ ] **Step 1: Write the failing test**

Create `MeetingBarCore/Tests/MeetingBarCoreTests/CountdownTests.swift`:

```swift
import XCTest
@testable import MeetingBarCore

final class CountdownTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_000_000)

    func testHoursAndMinutes() {
        let start = now.addingTimeInterval(2 * 3600 + 5 * 60)
        XCTAssertEqual(Countdown.label(from: now, to: start), "2h 5m")
    }

    func testMinutesOnly() {
        XCTAssertEqual(Countdown.label(from: now, to: now.addingTimeInterval(12 * 60)), "12m")
    }

    func testNowAtStart() {
        XCTAssertEqual(Countdown.label(from: now, to: now), "now")
    }

    func testNowWhenStarted() {
        XCTAssertEqual(Countdown.label(from: now, to: now.addingTimeInterval(-60)), "now")
    }

    func testUnderOneMinuteIsNow() {
        XCTAssertEqual(Countdown.label(from: now, to: now.addingTimeInterval(30)), "now")
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd MeetingBarCore && swift test --filter CountdownTests`
Expected: FAIL — `Countdown` not defined.

- [ ] **Step 3: Write the formatter**

Create `MeetingBarCore/Sources/MeetingBarCore/Countdown.swift`:

```swift
import Foundation

public enum Countdown {
    /// "2h 5m" when >= 1h out, "12m" when < 1h, "now" when under a minute or already started.
    public static func label(from now: Date, to start: Date) -> String {
        let remaining = start.timeIntervalSince(now)
        if remaining < 60 { return "now" }
        let totalMinutes = Int(remaining) / 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `cd MeetingBarCore && swift test --filter CountdownTests`
Expected: PASS (5 tests).

- [ ] **Step 5: Commit**

```bash
git add MeetingBarCore
git commit -m "feat: format meeting countdown labels"
```

---

## Task 7: PKCE + token-refresh logic (TDD)

**Files:**
- Create: `MeetingBarCore/Sources/MeetingBarCore/PKCE.swift`
- Create: `MeetingBarCore/Tests/MeetingBarCoreTests/PKCETests.swift`

- [ ] **Step 1: Write the failing test**

Uses the RFC 7636 Appendix B test vector for the verifier→challenge transform.

Create `MeetingBarCore/Tests/MeetingBarCoreTests/PKCETests.swift`:

```swift
import XCTest
@testable import MeetingBarCore

final class PKCETests: XCTestCase {
    func testChallengeMatchesRFCVector() {
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        XCTAssertEqual(PKCE.challenge(for: verifier), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    func testGeneratedVerifierIsURLSafeAndLongEnough() {
        let verifier = PKCE.makeVerifier()
        XCTAssertGreaterThanOrEqual(verifier.count, 43)
        let allowed = CharacterSet(charactersIn:
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        XCTAssertTrue(verifier.unicodeScalars.allSatisfy { allowed.contains($0) })
    }

    func testNeedsRefreshWithinBuffer() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        // Expires in 30s → within the 60s buffer → needs refresh.
        XCTAssertTrue(PKCE.needsRefresh(expiry: now.addingTimeInterval(30), now: now))
        // Expires in 10 min → fine.
        XCTAssertFalse(PKCE.needsRefresh(expiry: now.addingTimeInterval(600), now: now))
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd MeetingBarCore && swift test --filter PKCETests`
Expected: FAIL — `PKCE` not defined.

- [ ] **Step 3: Write the PKCE helpers**

Create `MeetingBarCore/Sources/MeetingBarCore/PKCE.swift`:

```swift
import Foundation
import CryptoKit

public enum PKCE {
    /// Random high-entropy code verifier, base64url of 32 random bytes (43 chars).
    public static func makeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64URL(Data(bytes))
    }

    /// code_challenge = base64url(SHA256(verifier)).
    public static func challenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return base64URL(Data(digest))
    }

    /// True when the access token is expired or within a 60s safety buffer.
    public static func needsRefresh(expiry: Date, now: Date) -> Bool {
        now >= expiry.addingTimeInterval(-60)
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `cd MeetingBarCore && swift test --filter PKCETests`
Expected: PASS (3 tests).

- [ ] **Step 5: Run the whole core suite and commit**

Run: `cd MeetingBarCore && swift test`
Expected: all tests pass.

```bash
git add MeetingBarCore
git commit -m "feat: PKCE code challenge and token-refresh decision"
```

---

## Task 8: Create the Xcode app target

**Files:**
- Create: Xcode project `MeetingBar.xcodeproj` and `MeetingBar/` sources (via Xcode GUI).

Manual, ~5 minutes. This produces a proper `.app` bundle with an Info.plist, which SPM executables do not.

- [ ] **Step 1: Create the app project**

Open Xcode → File → New → Project → macOS → **App** → Next.
Product Name `MeetingBar`, Interface **SwiftUI**, Language **Swift**, no tests needed.
Save it **inside** `/Users/mh/Thinking/meeting-bar/` (alongside `MeetingBarCore/`).

- [ ] **Step 2: Add the local core package as a dependency**

In Xcode: File → Add Package Dependencies → **Add Local…** → select the `MeetingBarCore/` folder → Add.
Then select the `MeetingBar` target → General → Frameworks, Libraries → **+** → add `MeetingBarCore`.

- [ ] **Step 3: Make it a menu-bar-only (agent) app**

Select the `MeetingBar` target → Info tab → add key **Application is agent (UIElement)** (`LSUIElement`) = **YES**. This hides the Dock icon.

- [ ] **Step 4: Verify it builds and runs**

Press **Run** (⌘R). Expected: app launches with no Dock icon and the default template window (we replace this next). Stop the app.

- [ ] **Step 5: Commit**

```bash
git add MeetingBar MeetingBar.xcodeproj
git commit -m "chore: scaffold MeetingBar Xcode app target with LSUIElement"
```

---

## Task 9: CalendarClient (TDD)

Testable via an injected HTTP fetcher. Tests cover request building and response decoding without hitting the network.

**Files:**
- Create: `MeetingBar/CalendarClient.swift`
- Create: `MeetingBar/CalendarClientTests.swift` (add to a new unit test target `MeetingBarTests` if the project has none — File → New → Target → Unit Testing Bundle).

- [ ] **Step 1: Write the failing test**

Create `MeetingBar/CalendarClientTests.swift`:

```swift
import XCTest
@testable import MeetingBar
@testable import MeetingBarCore

final class CalendarClientTests: XCTestCase {
    struct StubFetcher: HTTPFetching {
        let data: Data
        var capturedRequest: URLRequest?
        mutating func fetch(_ request: URLRequest) async throws -> Data {
            capturedRequest = request
            return data
        }
    }

    let responseJSON = """
    { "items": [ {
        "id": "abc", "summary": "Sync",
        "start": { "dateTime": "2026-07-21T14:00:00Z" },
        "end": { "dateTime": "2026-07-21T15:00:00Z" },
        "location": "https://acme.zoom.us/j/1"
    } ] }
    """.data(using: .utf8)!

    func testBuildsAuthorizedRequestAndDecodes() async throws {
        let stub = StubFetcher(data: responseJSON)
        let client = CalendarClient(fetcher: stub)
        let now = Date(timeIntervalSince1970: 1_000_000)

        let events = try await client.fetchUpcoming(token: "TOK", now: now, window: 6 * 3600)

        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.id, "abc")
    }

    func testRequestHasBearerHeaderAndCalendarPath() throws {
        let request = CalendarClient.makeRequest(
            token: "TOK",
            now: Date(timeIntervalSince1970: 1_000_000),
            window: 6 * 3600
        )
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer TOK")
        let url = request.url!.absoluteString
        XCTAssertTrue(url.contains("/calendars/primary/events"))
        XCTAssertTrue(url.contains("singleEvents=true"))
        XCTAssertTrue(url.contains("orderBy=startTime"))
        XCTAssertTrue(url.contains("timeMin="))
        XCTAssertTrue(url.contains("timeMax="))
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run in Xcode: ⌘U (or `xcodebuild test -scheme MeetingBar -destination 'platform=macOS'`).
Expected: FAIL — `CalendarClient` / `HTTPFetching` not defined.

- [ ] **Step 3: Write the client**

Create `MeetingBar/CalendarClient.swift`:

```swift
import Foundation
import MeetingBarCore

public protocol HTTPFetching {
    mutating func fetch(_ request: URLRequest) async throws -> Data
}

struct URLSessionFetcher: HTTPFetching {
    func fetch(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw CalendarError.badStatus
        }
        return data
    }
}

enum CalendarError: Error { case badStatus }

public struct CalendarClient {
    private var fetcher: HTTPFetching

    public init(fetcher: HTTPFetching = URLSessionFetcher()) {
        self.fetcher = fetcher
    }

    public mutating func fetchUpcoming(token: String,
                                       now: Date,
                                       window: TimeInterval) async throws -> [RawEvent] {
        let request = Self.makeRequest(token: token, now: now, window: window)
        let data = try await fetcher.fetch(request)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(RawEventList.self, from: data).items
    }

    static func makeRequest(token: String, now: Date, window: TimeInterval) -> URLRequest {
        var components = URLComponents(string:
            "https://www.googleapis.com/calendar/v3/calendars/primary/events")!
        let iso = ISO8601DateFormatter()
        components.queryItems = [
            .init(name: "singleEvents", value: "true"),
            .init(name: "orderBy", value: "startTime"),
            .init(name: "timeMin", value: iso.string(from: now)),
            .init(name: "timeMax", value: iso.string(from: now.addingTimeInterval(window))),
            .init(name: "maxResults", value: "20"),
        ]
        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run in Xcode: ⌘U. Expected: both CalendarClient tests PASS.

Note: `.iso8601` strategy does not parse fractional seconds; Google's timestamps have none for event times, so this is fine.

- [ ] **Step 5: Commit**

```bash
git add MeetingBar
git commit -m "feat: CalendarClient builds authorized request and decodes events"
```

---

## Task 10: TokenStore (protocol + Keychain)

**Files:**
- Create: `MeetingBar/TokenStore.swift`

No unit test (Keychain access in a test bundle needs entitlements/host app; the logic that uses it is tested via a fake in Task 12's ViewModel indirectly). Keep this file thin.

- [ ] **Step 1: Write the TokenStore**

Create `MeetingBar/TokenStore.swift`:

```swift
import Foundation

public struct TokenSet: Codable, Equatable {
    public var accessToken: String
    public var refreshToken: String
    public var expiry: Date
}

public protocol TokenStore {
    func load() -> TokenSet?
    func save(_ tokens: TokenSet)
    func clear()
}

/// Stores the token set as a single JSON blob in the login Keychain.
public final class KeychainTokenStore: TokenStore {
    private let account = "google-oauth-tokens"
    private let service = "com.meetingbar.tokens"

    public init() {}

    public func load() -> TokenSet? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(TokenSet.self, from: data)
    }

    public func save(_ tokens: TokenSet) {
        guard let data = try? JSONEncoder().encode(tokens) else { return }
        clear()
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
        ]
        SecItemAdd(attributes as CFDictionary, nil)
    }

    public func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
```

- [ ] **Step 2: Build to verify it compiles**

Run in Xcode: ⌘B. Expected: build succeeds.

- [ ] **Step 3: Commit**

```bash
git add MeetingBar
git commit -m "feat: TokenStore protocol and Keychain implementation"
```

---

## Task 11: AuthManager (PKCE OAuth flow)

**Files:**
- Create: `MeetingBar/AuthManager.swift`
- Create: `MeetingBar/Config.swift`

The interactive browser flow is verified by hand in Task 14. The token-exchange request shapes reuse the tested `PKCE` helpers.

- [ ] **Step 1: Add the config file**

Create `MeetingBar/Config.swift` (replace the placeholder with your Task 1 client ID before Task 14):

```swift
enum Config {
    /// From Google Cloud → Credentials → OAuth client ID (Desktop app).
    static let googleClientID = "REPLACE_WITH_YOUR_CLIENT_ID.apps.googleusercontent.com"
    static let scope = "https://www.googleapis.com/auth/calendar.readonly"
    /// Loopback redirect for desktop PKCE flow. Port chosen at runtime.
    static let redirectScheme = "http://127.0.0.1"
}
```

- [ ] **Step 2: Write the AuthManager**

Create `MeetingBar/AuthManager.swift`:

```swift
import Foundation
import AuthenticationServices
import MeetingBarCore

@MainActor
public final class AuthManager: NSObject, ObservableObject {
    @Published public private(set) var isAuthenticated: Bool

    private let store: TokenStore
    private var session: ASWebAuthenticationSession?

    public init(store: TokenStore = KeychainTokenStore()) {
        self.store = store
        self.isAuthenticated = store.load() != nil
    }

    /// Returns a valid access token, refreshing if needed. Throws if not authenticated.
    public func currentAccessToken() async throws -> String {
        guard var tokens = store.load() else { throw AuthError.notAuthenticated }
        if PKCE.needsRefresh(expiry: tokens.expiry, now: Date()) {
            tokens = try await refresh(tokens.refreshToken)
            store.save(tokens)
        }
        return tokens.accessToken
    }

    /// Interactive PKCE authorization via the system browser.
    public func authenticate() async throws {
        let verifier = PKCE.makeVerifier()
        let challenge = PKCE.challenge(for: verifier)
        let redirectPort = 0 // ASWebAuthenticationSession + loopback: see note in Task 14.

        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        let redirectURI = "\(Config.redirectScheme):\(redirectPort)"
        components.queryItems = [
            .init(name: "client_id", value: Config.googleClientID),
            .init(name: "redirect_uri", value: redirectURI),
            .init(name: "response_type", value: "code"),
            .init(name: "scope", value: Config.scope),
            .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "access_type", value: "offline"),
            .init(name: "prompt", value: "consent"),
        ]

        let code = try await authorize(url: components.url!, redirectURI: redirectURI)
        let tokens = try await exchange(code: code, verifier: verifier, redirectURI: redirectURI)
        store.save(tokens)
        isAuthenticated = true
    }

    public func signOut() {
        store.clear()
        isAuthenticated = false
    }

    // MARK: - Networking

    private func exchange(code: String, verifier: String, redirectURI: String) async throws -> TokenSet {
        try await tokenRequest(params: [
            "client_id": Config.googleClientID,
            "code": code,
            "code_verifier": verifier,
            "grant_type": "authorization_code",
            "redirect_uri": redirectURI,
        ])
    }

    private func refresh(_ refreshToken: String) async throws -> TokenSet {
        var tokens = try await tokenRequest(params: [
            "client_id": Config.googleClientID,
            "refresh_token": refreshToken,
            "grant_type": "refresh_token",
        ])
        // Google does not resend the refresh token on refresh; keep the existing one.
        if tokens.refreshToken.isEmpty { tokens.refreshToken = refreshToken }
        return tokens
    }

    private func tokenRequest(params: [String: String]) async throws -> TokenSet {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = params
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .urlQueryValueAllowed) ?? $0.value)" }
            .joined(separator: "&")
            .data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw AuthError.tokenRequestFailed
        }
        let body = try JSONDecoder().decode(TokenResponse.self, from: data)
        return TokenSet(
            accessToken: body.access_token,
            refreshToken: body.refresh_token ?? "",
            expiry: Date().addingTimeInterval(TimeInterval(body.expires_in))
        )
    }

    private func authorize(url: URL, redirectURI: String) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: url,
                callbackURLScheme: nil
            ) { callbackURL, error in
                if let error { continuation.resume(throwing: error); return }
                guard let callbackURL,
                      let code = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?
                        .queryItems?.first(where: { $0.name == "code" })?.value else {
                    continuation.resume(throwing: AuthError.noAuthCode); return
                }
                continuation.resume(returning: code)
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebSession = false
            self.session = session
            session.start()
        }
    }

    private struct TokenResponse: Decodable {
        let access_token: String
        let refresh_token: String?
        let expires_in: Int
    }

    public enum AuthError: Error { case notAuthenticated, noAuthCode, tokenRequestFailed }
}

extension AuthManager: ASWebAuthenticationPresentationContextProviding {
    public func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        ASPresentationAnchor()
    }
}

extension CharacterSet {
    static let urlQueryValueAllowed: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.remove(charactersIn: "+&=")
        return set
    }()
}
```

- [ ] **Step 3: Build to verify it compiles**

Run in Xcode: ⌘B. Expected: build succeeds.

- [ ] **Step 4: Commit**

```bash
git add MeetingBar
git commit -m "feat: AuthManager PKCE OAuth flow with token refresh"
```

> **Loopback note for Task 14:** `ASWebAuthenticationSession` with a real `http://127.0.0.1` loopback redirect needs a tiny local listener to catch the redirect, because it only auto-captures custom URL schemes. If the loopback capture misbehaves during manual testing, the fallback is to start a one-shot `Network.framework` `NWListener` on an ephemeral port, put that port in `redirect_uri`, and read the `code` from the incoming GET. This is a manual-verification refinement, called out again in Task 14.

---

## Task 12: MenuBarViewModel (TDD)

Drives the label and dropdown state from an injected calendar fetch + clock, so it is unit-testable without network or UI.

**Files:**
- Create: `MeetingBar/MenuBarViewModel.swift`
- Create: `MeetingBar/MenuBarViewModelTests.swift`

- [ ] **Step 1: Write the failing test**

Create `MeetingBar/MenuBarViewModelTests.swift`:

```swift
import XCTest
@testable import MeetingBar
@testable import MeetingBarCore

final class MenuBarViewModelTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_000_000)

    private func meeting(id: String, startOffset: TimeInterval) -> Meeting {
        Meeting(id: id, title: "M-\(id)",
                start: now.addingTimeInterval(startOffset),
                end: now.addingTimeInterval(startOffset + 3600),
                zoomURL: URL(string: "https://acme.zoom.us/j/\(id)")!)
    }

    func testLabelShowsTitleAndCountdownForNextMeeting() {
        let vm = MenuBarViewModel()
        vm.update(meetings: [meeting(id: "b", startOffset: 3600),
                             meeting(id: "a", startOffset: 720)], now: now)
        XCTAssertEqual(vm.barLabel, "M-a · 12m")
        XCTAssertFalse(vm.isIdle)
        XCTAssertEqual(vm.upcoming.count, 2)
    }

    func testIdleWhenNoMeetings() {
        let vm = MenuBarViewModel()
        vm.update(meetings: [], now: now)
        XCTAssertTrue(vm.isIdle)
        XCTAssertNil(vm.barLabel)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run in Xcode: ⌘U. Expected: FAIL — `MenuBarViewModel` not defined.

- [ ] **Step 3: Write the ViewModel**

Create `MeetingBar/MenuBarViewModel.swift`:

```swift
import Foundation
import SwiftUI
import MeetingBarCore

@MainActor
public final class MenuBarViewModel: ObservableObject {
    @Published public private(set) var upcoming: [Meeting] = []
    @Published public private(set) var barLabel: String?
    @Published public var errorMessage: String?

    public var isIdle: Bool { upcoming.isEmpty }
    public var next: Meeting? { upcoming.first }

    private let window: TimeInterval = 6 * 3600
    private var pollTimer: Timer?
    private var tickTimer: Timer?
    private var fetch: (() async throws -> [Meeting])?

    public init() {}

    /// Wire in the real data source (called from the App with a live closure).
    public func configure(fetch: @escaping () async throws -> [Meeting]) {
        self.fetch = fetch
    }

    /// Pure state update — used by tests and by refresh().
    public func update(meetings: [Meeting], now: Date) {
        upcoming = meetings
        recomputeLabel(now: now)
    }

    private func recomputeLabel(now: Date) {
        guard let next else { barLabel = nil; return }
        barLabel = "\(next.title) · \(Countdown.label(from: now, to: next.start))"
    }

    public func refresh() async {
        guard let fetch else { return }
        do {
            let meetings = try await fetch()
            errorMessage = nil
            update(meetings: meetings, now: Date())
        } catch {
            errorMessage = "Couldn’t reach Google Calendar."
        }
    }

    public func start() {
        Task { await refresh() }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { await self?.refresh() }
        }
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.recomputeLabel(now: Date()) }
        }
    }
}
```

- [ ] **Step 4: Run tests to verify they pass**

Run in Xcode: ⌘U. Expected: both ViewModel tests PASS.

- [ ] **Step 5: Commit**

```bash
git add MeetingBar
git commit -m "feat: MenuBarViewModel drives label and dropdown state"
```

---

## Task 13: Wire up the MenuBarExtra UI

**Files:**
- Modify: `MeetingBar/MeetingBarApp.swift` (replace the template).
- Delete: `MeetingBar/ContentView.swift` (template default, if present).

- [ ] **Step 1: Replace the app entry point**

Replace the contents of `MeetingBar/MeetingBarApp.swift`:

```swift
import SwiftUI
import MeetingBarCore

@main
struct MeetingBarApp: App {
    @StateObject private var auth = AuthManager()
    @StateObject private var viewModel = MenuBarViewModel()

    var body: some Scene {
        MenuBarExtra {
            DropdownView(auth: auth, viewModel: viewModel)
        } label: {
            if let label = viewModel.barLabel {
                Text(label)
            } else {
                Image(systemName: "calendar")
                    .foregroundStyle(.secondary)
            }
        }
        .menuBarExtraStyle(.window)
        .onChange(of: auth.isAuthenticated) { _, authed in
            if authed { wire() }
        }
    }

    private func wire() {
        viewModel.configure {
            var client = CalendarClient()
            let token = try await auth.currentAccessToken()
            let raw = try await client.fetchUpcoming(token: token, now: Date(), window: 6 * 3600)
            return MeetingFilter.eligible(raw, now: Date(), window: 6 * 3600)
        }
        viewModel.start()
    }
}

struct DropdownView: View {
    @ObservedObject var auth: AuthManager
    @ObservedObject var viewModel: MenuBarViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !auth.isAuthenticated {
                Button("Connect Google Calendar") { Task { try? await auth.authenticate() } }
            } else if let next = viewModel.next {
                VStack(alignment: .leading, spacing: 4) {
                    Text(next.title).font(.headline)
                    Text(next.start.formatted(date: .omitted, time: .shortened))
                        .foregroundStyle(.secondary)
                    Button("Join Zoom") { NSWorkspace.shared.open(next.zoomURL) }
                        .buttonStyle(.borderedProminent)
                }
                if viewModel.upcoming.count > 1 {
                    Divider()
                    Text("Later today").font(.caption).foregroundStyle(.secondary)
                    ForEach(viewModel.upcoming.dropFirst(), id: \.id) { m in
                        Button {
                            NSWorkspace.shared.open(m.zoomURL)
                        } label: {
                            HStack {
                                Text(m.title)
                                Spacer()
                                Text(m.start.formatted(date: .omitted, time: .shortened))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                Text("No Zoom meetings in the next 6 hours.")
                    .foregroundStyle(.secondary)
            }

            if let error = viewModel.errorMessage {
                Text(error).font(.caption).foregroundStyle(.orange)
            }

            Divider()
            Button("Refresh") { Task { await viewModel.refresh() } }
            if auth.isAuthenticated {
                Button("Sign out") { auth.signOut() }
            }
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
        .padding(12)
        .frame(width: 260)
    }
}
```

- [ ] **Step 2: Delete the template ContentView if present**

If `MeetingBar/ContentView.swift` exists, delete it (Xcode → right-click → Delete → Move to Trash) so there is no unused template view.

- [ ] **Step 3: Build**

Run in Xcode: ⌘B. Expected: build succeeds.

- [ ] **Step 4: Commit**

```bash
git add MeetingBar
git commit -m "feat: MenuBarExtra UI with connect, join, upcoming, and idle states"
```

---

## Task 14: End-to-end manual verification

No new code (unless the loopback fallback is needed). ~20 minutes.

- [ ] **Step 1: Insert your real client ID**

Edit `MeetingBar/Config.swift` → set `googleClientID` to the value from Task 1, Step 4.
Do not commit this change to any public remote.

- [ ] **Step 2: Run and connect**

⌘R. Click the menu bar `calendar` icon → **Connect Google Calendar** → complete the Google sign-in + consent in the browser.
Expected: the dropdown flips to the authenticated state.

> If the browser completes but the app never receives the code, apply the loopback listener fallback from the Task 11 note: start an `NWListener` on an ephemeral port, set `redirect_uri` to `http://127.0.0.1:<that port>`, and resolve the `code` from the incoming request. Re-run and retry the connect.

- [ ] **Step 3: Verify the happy path**

Create (or confirm) a Google Calendar event on your **primary** calendar, **accepted**, starting within 6 hours, with a Zoom link in the location or description.
In the app: click **Refresh**.
Expected: menu bar shows `Title · <countdown>`; dropdown shows the meeting with a **Join Zoom** button. Click it → Zoom opens the meeting.

- [ ] **Step 4: Verify the filters exclude noise**

Confirm none of these appear: a non-Zoom event, an all-day event, a declined event, and an event starting more than 6 hours out.
Expected: none show; if none are eligible, the menu bar shows only the faint `calendar` icon and the dropdown says "No Zoom meetings in the next 6 hours."

- [ ] **Step 5: Verify persistence**

Quit the app (dropdown → Quit) and relaunch (⌘R).
Expected: it comes back already authenticated (token loaded from Keychain), no re-login needed.

- [ ] **Step 6: Final commit**

```bash
git add -A
git commit -m "chore: meeting-bar v1 verified end to end"
```

---

## Definition of Done

- `cd MeetingBarCore && swift test` — all core tests green.
- Xcode ⌘U — `CalendarClient` and `MenuBarViewModel` tests green.
- Manual: connect works, an eligible Zoom meeting shows as `Title · countdown`, Join opens Zoom, the four excluded event types stay hidden, idle shows only the faint icon, and auth persists across relaunch.
