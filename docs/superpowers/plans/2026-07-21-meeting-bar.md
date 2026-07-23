# Meeting Bar Implementation Plan

> **Note:** Tasks 1 and 9–11 (Google Calendar API / OAuth) were superseded during
> implementation. The shipped app reads the local macOS Calendar via EventKit — see
> the **EventKit Pivot** section near the end. The current design lives in
> `docs/superpowers/specs/2026-07-21-meeting-bar-design.md`.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A native macOS menu bar app that shows the next accepted Zoom meeting on the primary Google Calendar as `Title · countdown`, with a dropdown to join.

**Architecture:** Two Swift Package Manager packages, no Xcode. `MeetingBarCore` is a pure library (models, Zoom-link extraction, eligibility filter, countdown formatting, PKCE crypto, token-refresh logic) fully testable via `swift test`. `MeetingBar` is an app package with a `MeetingBarKit` library (OAuth, Keychain, networking, timers, `MenuBarExtra` UI) and a thin `MeetingBar` executable that launches it. Built and run entirely from the terminal (`swift build` / `swift run` / `swift test`).

**Tech Stack:** Swift, SwiftUI `MenuBarExtra` (macOS 13+), Swift Package Manager + XCTest, CryptoKit, `NSApp.setActivationPolicy(.accessory)` for a Dock-less menu-bar app, OAuth 2.0 PKCE via the system browser + a `Network.framework` loopback listener, Google Calendar API v3, macOS Keychain.

---

## File Structure

**Package `MeetingBarCore/` (pure logic, command-line testable):**
- `Package.swift` — package manifest, one library target + test target.
- `Sources/MeetingBarCore/RawEvent.swift` — Codable models for the Google events.list response.
- `Sources/MeetingBarCore/ZoomLinkExtractor.swift` — event → Zoom `URL?`.
- `Sources/MeetingBarCore/Meeting.swift` — eligible-meeting output type.
- `Sources/MeetingBarCore/MeetingFilter.swift` — apply the 4 rules + 6h window + sort.
- `Sources/MeetingBarCore/Countdown.swift` — format a time interval as `2h 5m` / `12m` / `now`.
- `Sources/MeetingBarCore/PKCE.swift` — code verifier/challenge + token-refresh decision.
- `Tests/MeetingBarCoreTests/*.swift` — one test file per source unit above.

**App package `MeetingBar/` (SwiftPM, built + run from the terminal — no Xcode):**
- `Package.swift` — library target `MeetingBarKit` + executable target `MeetingBar` + test target `MeetingBarKitTests`; depends on `../MeetingBarCore`.
- `Sources/MeetingBar/main.swift` — the executable entry point: `MeetingBarApp.main()`.
- `Sources/MeetingBarKit/MeetingBarApp.swift` — the `App` + `MenuBarExtra` scene + `AppDelegate` (sets `.accessory` policy to hide the Dock icon); wires ViewModel to UI.
- `Sources/MeetingBarKit/MenuBarViewModel.swift` — owns timers, calls `CalendarClient`, exposes label + dropdown state.
- `Sources/MeetingBarKit/CalendarClient.swift` — builds the API request, decodes `[RawEvent]`.
- `Sources/MeetingBarKit/AuthManager.swift` — PKCE OAuth via system browser + loopback listener, uses `TokenStore`.
- `Sources/MeetingBarKit/LoopbackListener.swift` — one-shot local HTTP listener that captures the OAuth redirect `code`.
- `Sources/MeetingBarKit/TokenStore.swift` — `TokenStore` protocol + `KeychainTokenStore`.
- `Sources/MeetingBarKit/Config.swift` — OAuth client ID constant.
- `Tests/MeetingBarKitTests/*.swift` — CalendarClient, MenuBarViewModel, LoopbackListener parsing.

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
On **Test users**: add your own Google address (`you@example.com`) → Save.
Leave publishing status as **Testing** (no verification review needed for personal use).

- [ ] **Step 4: Create an OAuth client ID (Desktop app)**

APIs & Services → **Credentials** → Create Credentials → **OAuth client ID** → Application type **Desktop app** → name `meeting-bar-desktop` → Create.
Copy the **Client ID** (looks like `1234-abc.apps.googleusercontent.com`). A desktop client uses PKCE + loopback and needs no secret at runtime.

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

> **STATUS: DONE.** Package scaffolded, `.gitignore` added, smoke test green.

---

## Task 3: RawEvent model + JSON decoding (TDD)

**Files:**
- Create: `MeetingBarCore/Sources/MeetingBarCore/RawEvent.swift`
- Create: `MeetingBarCore/Tests/MeetingBarCoreTests/RawEventTests.swift`

Decode the Google Calendar `events.list` response. Uses a decoder with `.iso8601` date strategy (also used by the real client). Adds public memberwise initializers to all structs so later test files can construct events directly.

- [ ] **Step 1: Write the failing test** using the JSON fixture + `.iso8601` decoder, asserting decoded fields for a timed event and an all-day event.
- [ ] **Step 2: Run, confirm FAIL** (`RawEventList` not defined).
- [ ] **Step 3: Implement** `RawEventList`, `RawEvent`, `EventDate`, `ConferenceData`, `EntryPoint`, `Attendee` (with `self`→`isSelf` CodingKey), all `Decodable` with public memberwise inits defaulting to nil.
- [ ] **Step 4: Run, confirm PASS**; run full `swift test`.
- [ ] **Step 5: Commit** `feat: decode Google Calendar events.list into RawEvent`.

> **STATUS: DONE.** 2/2 tests, public inits added (commit `45bff80`).

---

## Task 4: ZoomLinkExtractor (TDD)

- [ ] Precedence conferenceData → location → description; regex `#"https://[a-z0-9.-]*zoom\.us/(?:j|my|w)/[^\s"'<>]+"#` (case-insensitive); accepts `/j/`, `/my/`, `/w/`, rejects non-Zoom. Tests + implementation.
- [ ] Commit `feat: extract Zoom links from conferenceData, location, description`.

> **STATUS: DONE.** 5/5 tests (commit `535d6f1`, comment clarified in `64ce12b`).

---

## Task 5: Meeting model + MeetingFilter (TDD)

Eligibility (all): has Zoom link; not all-day (`start.dateTime != nil`); accepted (self-attendee `responseStatus == "accepted"`, OR no attendees = self-organized); not ended (`end > now`); starts before `now + window`. Sorted by start ascending.

- [ ] Tests + `Meeting` struct + `MeetingFilter.eligible(_:now:window:)`.
- [ ] Commit `feat: filter events to eligible Zoom meetings within 6h window`.

> **STATUS: DONE.** 4/4 tests (commit `6292ac7`).

---

## Task 6: Countdown formatting (TDD)

`Countdown.label(from:to:)` → `2h 5m` (≥1h), `12m` (<1h), `now` (<1min or started).

- [ ] Tests + implementation. Commit `feat: format meeting countdown labels`.

> **STATUS: DONE.** 5/5 tests (commit `7365d54`).

---

## Task 7: PKCE + token-refresh logic (TDD)

`PKCE.makeVerifier()`, `PKCE.challenge(for:)` = base64url(SHA256(verifier)) (RFC 7636 Appendix B vector), `PKCE.needsRefresh(expiry:now:)` with 60s buffer.

- [ ] Tests + implementation. Commit `feat: PKCE code challenge and token-refresh decision`.

> **STATUS: DONE.** 3/3 tests, RFC vector confirmed (commit `d4a84ff`). Core package reviewed + APPROVED, 19/19 green.

---

## Task 8: Scaffold the app package (SwiftPM, no Xcode)

**Files:**
- Create: `MeetingBar/Package.swift`
- Create: `MeetingBar/Sources/MeetingBar/main.swift`
- Create: `MeetingBar/Sources/MeetingBarKit/MeetingBarApp.swift`

- [ ] **Step 1: Create the manifest**

Create `MeetingBar/Package.swift`:

```swift
// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MeetingBar",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(path: "../MeetingBarCore"),
    ],
    targets: [
        .target(
            name: "MeetingBarKit",
            dependencies: [.product(name: "MeetingBarCore", package: "MeetingBarCore")]
        ),
        .executableTarget(
            name: "MeetingBar",
            dependencies: ["MeetingBarKit"]
        ),
        .testTarget(
            name: "MeetingBarKitTests",
            dependencies: ["MeetingBarKit"]
        ),
    ]
)
```

- [ ] **Step 2: Create the executable entry point**

Create `MeetingBar/Sources/MeetingBar/main.swift`:

```swift
import MeetingBarKit

MeetingBarApp.main()
```

- [ ] **Step 3: Create a minimal menu bar app**

Create `MeetingBar/Sources/MeetingBarKit/MeetingBarApp.swift`:

```swift
import SwiftUI
import AppKit

public struct MeetingBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    public init() {}

    public var body: some Scene {
        MenuBarExtra("Meeting Bar", systemImage: "calendar") {
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu-bar-only: no Dock icon, no app menu. Replaces LSUIElement=YES.
        NSApp.setActivationPolicy(.accessory)
    }
}
```

- [ ] **Step 4: Build**

Run: `cd MeetingBar && swift build`
Expected: build succeeds.

- [ ] **Step 5: Verify it launches (background run)**

Run: `cd MeetingBar && swift run &` then wait ~3s. Expected: a `calendar` icon appears in the menu bar with no Dock icon. Click it → shows Quit. Then stop it: `kill %1` (or click Quit).
(If you are a headless subagent and cannot see the menu bar, instead confirm the process starts without crashing: `swift run & sleep 3; kill %1` and check there was no crash output.)

- [ ] **Step 6: Commit**

```bash
cd /Users/mh/Thinking/meeting-bar
git add MeetingBar
git commit -m "chore: scaffold MeetingBar app package with Dock-less menu bar"
```

Note: add `MeetingBar/.build/` to a `.gitignore` if not already ignored (mirror the core package's `.gitignore`).

---

## Task 9: CalendarClient (TDD)

Testable via an injected HTTP fetcher — no network in tests.

**Files:**
- Create: `MeetingBar/Sources/MeetingBarKit/CalendarClient.swift`
- Create: `MeetingBar/Tests/MeetingBarKitTests/CalendarClientTests.swift`

- [ ] **Step 1: Write the failing test**

Create `MeetingBar/Tests/MeetingBarKitTests/CalendarClientTests.swift`:

```swift
import XCTest
@testable import MeetingBarKit
@testable import MeetingBarCore

final class CalendarClientTests: XCTestCase {
    struct StubFetcher: HTTPFetching {
        let data: Data
        func fetch(_ request: URLRequest) async throws -> Data { data }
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
        let client = CalendarClient(fetcher: StubFetcher(data: responseJSON))
        let now = Date(timeIntervalSince1970: 1_000_000)
        let events = try await client.fetchUpcoming(token: "TOK", now: now, window: 6 * 3600)
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.id, "abc")
    }

    func testRequestHasBearerHeaderAndCalendarPath() throws {
        let request = CalendarClient.makeRequest(
            token: "TOK", now: Date(timeIntervalSince1970: 1_000_000), window: 6 * 3600)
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

- [ ] **Step 2: Run, confirm FAIL** (`CalendarClient` / `HTTPFetching` not defined).

Run: `cd MeetingBar && swift test --filter CalendarClientTests`

- [ ] **Step 3: Implement**

Create `MeetingBar/Sources/MeetingBarKit/CalendarClient.swift`:

```swift
import Foundation
import MeetingBarCore

protocol HTTPFetching {
    func fetch(_ request: URLRequest) async throws -> Data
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

struct CalendarClient {
    private let fetcher: HTTPFetching

    init(fetcher: HTTPFetching = URLSessionFetcher()) {
        self.fetcher = fetcher
    }

    func fetchUpcoming(token: String, now: Date, window: TimeInterval) async throws -> [RawEvent] {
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

- [ ] **Step 4: Run, confirm PASS** (2 tests). Note: `.iso8601` does not parse fractional seconds; Google event times have none.
- [ ] **Step 5: Commit** `feat: CalendarClient builds authorized request and decodes events`.

---

## Task 10: TokenStore (protocol + Keychain)

**Files:**
- Create: `MeetingBar/Sources/MeetingBarKit/TokenStore.swift`

No unit test (Keychain needs a host app context; the consuming logic is exercised via AuthManager). Keep this file thin.

- [ ] **Step 1: Write the TokenStore**

Create `MeetingBar/Sources/MeetingBarKit/TokenStore.swift`:

```swift
import Foundation

struct TokenSet: Codable, Equatable {
    var accessToken: String
    var refreshToken: String
    var expiry: Date
}

protocol TokenStore {
    func load() -> TokenSet?
    func save(_ tokens: TokenSet)
    func clear()
}

/// Stores the token set as a single JSON blob in the login Keychain.
final class KeychainTokenStore: TokenStore {
    private let account = "google-oauth-tokens"
    private let service = "com.meetingbar.tokens"

    func load() -> TokenSet? {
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

    func save(_ tokens: TokenSet) {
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

    func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
```

- [ ] **Step 2: Build** (`cd MeetingBar && swift build`). Expected: succeeds.
- [ ] **Step 3: Commit** `feat: TokenStore protocol and Keychain implementation`.

---

## Task 11: AuthManager + loopback listener (PKCE OAuth, no ASWebAuthenticationSession)

**Files:**
- Create: `MeetingBar/Sources/MeetingBarKit/Config.swift`
- Create: `MeetingBar/Sources/MeetingBarKit/LoopbackListener.swift`
- Create: `MeetingBar/Sources/MeetingBarKit/AuthManager.swift`
- Create: `MeetingBar/Tests/MeetingBarKitTests/LoopbackListenerTests.swift`

OAuth uses the desktop PKCE + loopback flow: open Google's consent page in the system browser, run a one-shot local HTTP server on an ephemeral `127.0.0.1` port, and read the `code` from the redirect. The redirect-parsing is a pure static function with unit tests.

- [ ] **Step 1: Add the config file**

Create `MeetingBar/Sources/MeetingBarKit/Config.swift` (replace the placeholder with your Task 1 client ID before Task 14):

```swift
enum Config {
    /// From Google Cloud → Credentials → OAuth client ID (Desktop app).
    static let googleClientID = "REPLACE_WITH_YOUR_CLIENT_ID.apps.googleusercontent.com"
    static let scope = "https://www.googleapis.com/auth/calendar.readonly"
}
```

- [ ] **Step 2: Write the failing test for redirect parsing**

Create `MeetingBar/Tests/MeetingBarKitTests/LoopbackListenerTests.swift`:

```swift
import XCTest
@testable import MeetingBarKit

final class LoopbackListenerTests: XCTestCase {
    func testParsesCodeFromRequestLine() {
        let request = "GET /?code=ABC123&scope=cal HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
        XCTAssertEqual(LoopbackListener.parseCode(from: request), "ABC123")
    }

    func testReturnsNilWhenNoCode() {
        XCTAssertNil(LoopbackListener.parseCode(from: "GET /?error=access_denied HTTP/1.1\r\n\r\n"))
        XCTAssertNil(LoopbackListener.parseCode(from: "garbage"))
    }
}
```

- [ ] **Step 3: Run, confirm FAIL** (`LoopbackListener` not defined).

Run: `cd MeetingBar && swift test --filter LoopbackListenerTests`

- [ ] **Step 4: Implement the loopback listener**

Create `MeetingBar/Sources/MeetingBarKit/LoopbackListener.swift`:

```swift
import Foundation
import Network

/// One-shot local HTTP listener that captures the OAuth `code` from the loopback redirect.
final class LoopbackListener {
    private var listener: NWListener?
    private var codeContinuation: CheckedContinuation<String, Error>?

    /// Starts on an ephemeral 127.0.0.1 port and returns that port number.
    func start() async throws -> UInt16 {
        let listener = try NWListener(using: .tcp, on: .any)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        return try await withCheckedThrowingContinuation { cont in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if let port = listener.port?.rawValue {
                        cont.resume(returning: port)
                    } else {
                        cont.resume(throwing: AuthManager.AuthError.listenerFailed)
                    }
                case .failed(let error):
                    cont.resume(throwing: error)
                default:
                    break
                }
            }
            listener.start(queue: .main)
        }
    }

    /// Suspends until the browser hits the redirect, then returns the `code` value.
    func waitForCode() async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            self.codeContinuation = cont
        }
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: .main)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let self else { return }
            let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let code = Self.parseCode(from: request)

            let body = "Meeting Bar is connected. You can close this tab."
            let response = """
            HTTP/1.1 200 OK\r
            Content-Type: text/plain\r
            Content-Length: \(body.utf8.count)\r
            Connection: close\r
            \r
            \(body)
            """
            connection.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in
                connection.cancel()
            })

            self.listener?.cancel()
            self.listener = nil
            if let code {
                self.codeContinuation?.resume(returning: code)
            } else {
                self.codeContinuation?.resume(throwing: AuthManager.AuthError.noAuthCode)
            }
            self.codeContinuation = nil
        }
    }

    /// Parses `code` from the request line: "GET /?code=XYZ&... HTTP/1.1".
    static func parseCode(from request: String) -> String? {
        guard let firstLine = request.split(separator: "\r\n", omittingEmptySubsequences: false).first
        else { return nil }
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let path = String(parts[1])
        guard let comps = URLComponents(string: "http://127.0.0.1\(path)") else { return nil }
        return comps.queryItems?.first(where: { $0.name == "code" })?.value
    }
}
```

- [ ] **Step 5: Run, confirm the parsing tests PASS** (2 tests).

- [ ] **Step 6: Implement the AuthManager**

Create `MeetingBar/Sources/MeetingBarKit/AuthManager.swift`:

```swift
import Foundation
import AppKit
import MeetingBarCore

@MainActor
final class AuthManager: ObservableObject {
    @Published private(set) var isAuthenticated: Bool

    private let store: TokenStore

    init(store: TokenStore = KeychainTokenStore()) {
        self.store = store
        self.isAuthenticated = store.load() != nil
    }

    /// Returns a valid access token, refreshing if needed. Throws if not authenticated.
    func currentAccessToken() async throws -> String {
        guard var tokens = store.load() else { throw AuthError.notAuthenticated }
        if PKCE.needsRefresh(expiry: tokens.expiry, now: Date()) {
            tokens = try await refresh(tokens.refreshToken)
            store.save(tokens)
        }
        return tokens.accessToken
    }

    /// Interactive PKCE authorization: system browser + loopback redirect capture.
    func authenticate() async throws {
        let verifier = PKCE.makeVerifier()
        let challenge = PKCE.challenge(for: verifier)

        let listener = LoopbackListener()
        let port = try await listener.start()
        let redirectURI = "http://127.0.0.1:\(port)"

        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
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
        NSWorkspace.shared.open(components.url!)

        let code = try await listener.waitForCode()
        let tokens = try await exchange(code: code, verifier: verifier, redirectURI: redirectURI)
        store.save(tokens)
        isAuthenticated = true
    }

    func signOut() {
        store.clear()
        isAuthenticated = false
    }

    // MARK: - Token endpoint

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

    private struct TokenResponse: Decodable {
        let access_token: String
        let refresh_token: String?
        let expires_in: Int
    }

    enum AuthError: Error { case notAuthenticated, noAuthCode, tokenRequestFailed, listenerFailed }
}

extension CharacterSet {
    static let urlQueryValueAllowed: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.remove(charactersIn: "+&=")
        return set
    }()
}
```

- [ ] **Step 7: Build + run tests** (`cd MeetingBar && swift build && swift test`). Expected: build succeeds; all `MeetingBarKitTests` pass (CalendarClient + LoopbackListener).
- [ ] **Step 8: Commit** `feat: AuthManager PKCE OAuth via browser and loopback listener`.

---

## Task 12: MenuBarViewModel (TDD)

Drives label + dropdown state from an injected fetch + clock; unit-testable without network or UI.

**Files:**
- Create: `MeetingBar/Sources/MeetingBarKit/MenuBarViewModel.swift`
- Create: `MeetingBar/Tests/MeetingBarKitTests/MenuBarViewModelTests.swift`

- [ ] **Step 1: Write the failing test**

Create `MeetingBar/Tests/MeetingBarKitTests/MenuBarViewModelTests.swift`:

```swift
import XCTest
@testable import MeetingBarKit
@testable import MeetingBarCore

@MainActor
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
        XCTAssertEqual(vm.barLabel, "M-b · 1h 0m")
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

Note: `update(meetings:)` takes already-ordered meetings; it does not re-sort (sorting is `MeetingFilter`'s job). So the first element is treated as next — here `M-b`. The real data path always feeds sorted meetings from `MeetingFilter`.

- [ ] **Step 2: Run, confirm FAIL** (`MenuBarViewModel` not defined).

Run: `cd MeetingBar && swift test --filter MenuBarViewModelTests`

- [ ] **Step 3: Implement**

Create `MeetingBar/Sources/MeetingBarKit/MenuBarViewModel.swift`:

```swift
import Foundation
import SwiftUI
import MeetingBarCore

@MainActor
final class MenuBarViewModel: ObservableObject {
    @Published private(set) var upcoming: [Meeting] = []
    @Published private(set) var barLabel: String?
    @Published var errorMessage: String?

    var isIdle: Bool { upcoming.isEmpty }
    var next: Meeting? { upcoming.first }

    private var pollTimer: Timer?
    private var tickTimer: Timer?
    private var fetch: (() async throws -> [Meeting])?

    /// Wire in the real data source (called from the App with a live closure).
    func configure(fetch: @escaping () async throws -> [Meeting]) {
        self.fetch = fetch
    }

    /// Pure state update — used by tests and by refresh().
    func update(meetings: [Meeting], now: Date) {
        upcoming = meetings
        recomputeLabel(now: now)
    }

    private func recomputeLabel(now: Date) {
        guard let next else { barLabel = nil; return }
        barLabel = "\(next.title) · \(Countdown.label(from: now, to: next.start))"
    }

    func refresh() async {
        guard let fetch else { return }
        do {
            let meetings = try await fetch()
            errorMessage = nil
            update(meetings: meetings, now: Date())
        } catch {
            errorMessage = "Couldn’t reach Google Calendar."
        }
    }

    func start() {
        Task { await refresh() }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.recomputeLabel(now: Date()) }
        }
    }
}
```

- [ ] **Step 4: Run, confirm PASS** (2 tests). Then full `swift test`.
- [ ] **Step 5: Commit** `feat: MenuBarViewModel drives label and dropdown state`.

---

## Task 13: Wire up the MenuBarExtra UI

**Files:**
- Modify: `MeetingBar/Sources/MeetingBarKit/MeetingBarApp.swift` (replace the minimal Task 8 version).

- [ ] **Step 1: Replace the app file**

Replace the contents of `MeetingBar/Sources/MeetingBarKit/MeetingBarApp.swift`:

```swift
import SwiftUI
import AppKit
import MeetingBarCore

public struct MeetingBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var auth = AuthManager()
    @StateObject private var viewModel = MenuBarViewModel()

    public init() {}

    public var body: some Scene {
        MenuBarExtra {
            DropdownView(auth: auth, viewModel: viewModel)
        } label: {
            if let label = viewModel.barLabel {
                Text(label)
            } else {
                Image(systemName: "calendar")
            }
        }
        .menuBarExtraStyle(.window)
        .onChange(of: auth.isAuthenticated) { authed in
            if authed { wire() }
        }
    }

    private func wire() {
        viewModel.configure {
            let token = try await auth.currentAccessToken()
            let client = CalendarClient()
            let raw = try await client.fetchUpcoming(token: token, now: Date(), window: 6 * 3600)
            return MeetingFilter.eligible(raw, now: Date(), window: 6 * 3600)
        }
        viewModel.start()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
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

- [ ] **Step 2: Build** (`cd MeetingBar && swift build`). Expected: succeeds.
- [ ] **Step 3: Run the full suite** (`swift test` in both packages). Expected: all green.
- [ ] **Step 4: Commit** `feat: MenuBarExtra UI with connect, join, upcoming, and idle states`.

---

## Task 14: End-to-end manual verification

Requires you at the screen (menu bar is visual). No Xcode. ~15 minutes.

- [ ] **Step 1: Insert your real client ID**

Edit `MeetingBar/Sources/MeetingBarKit/Config.swift` → set `googleClientID` to the value from Task 1, Step 4. Do not commit this to any public remote.

- [ ] **Step 2: Run and connect**

Run: `cd MeetingBar && swift run`
Click the menu bar `calendar` icon → **Connect Google Calendar**. Your browser opens Google's consent page; sign in and approve. The browser shows "Meeting Bar is connected."
Expected: the dropdown flips to the authenticated state.

- [ ] **Step 3: Verify the happy path**

Confirm a Google Calendar event on your **primary** calendar, **accepted**, starting within 6 hours, with a Zoom link in the location or description.
Click **Refresh**.
Expected: menu bar shows `Title · <countdown>`; dropdown shows the meeting with **Join Zoom**. Click it → Zoom opens.

- [ ] **Step 4: Verify the filters exclude noise**

Confirm none appear: a non-Zoom event, an all-day event, a declined event, an event >6h out. If none are eligible, the menu bar shows only the faint `calendar` icon and the dropdown says "No Zoom meetings in the next 6 hours."

- [ ] **Step 5: Verify persistence**

Quit (dropdown → Quit) and relaunch (`swift run`). Expected: already authenticated (token from Keychain), no re-login.

- [ ] **Step 6: Final commit**

```bash
cd /Users/mh/Thinking/meeting-bar
git add -A
git commit -m "chore: meeting-bar v1 verified end to end"
```

> **Fallback if the menu bar item doesn't appear under `swift run`:** SwiftUI `MenuBarExtra` from a bundle-less SwiftPM executable is usually fine with `.accessory` policy, but if it misbehaves, switch `MeetingBarApp` to an AppKit `NSStatusItem` created in `AppDelegate.applicationDidFinishLaunching`, hosting `DropdownView` in an `NSPopover`. Same ViewModel/Auth wiring; only the shell changes.

---

---

# EventKit Pivot (2026-07-22)

The Google-API path (Tasks 1, 9, 10, 11) is **superseded** — the user's managed Workspace
domain blocks unverified third-party OAuth apps. We now read the local macOS Calendar via
EventKit. Tasks 2–8, 12, 13 (core logic, ViewModel, scaffold, UI shell) carry over; the
Google source layer is replaced. Two pivot tasks below.

## Task P1: Refactor Core onto a source-neutral `CalendarEvent` (TDD)

Replace the Google `RawEvent` shape with a neutral `CalendarEvent`; refactor
`ZoomLinkExtractor` and `MeetingFilter` to operate on it; delete `RawEvent` and `PKCE`.

**Files (in `MeetingBarCore/`):**
- Create `Sources/MeetingBarCore/CalendarEvent.swift`
- Rewrite `Sources/MeetingBarCore/ZoomLinkExtractor.swift`, `Sources/MeetingBarCore/MeetingFilter.swift`
- Rewrite tests `Tests/MeetingBarCoreTests/ZoomLinkExtractorTests.swift`, `MeetingFilterTests.swift`
- Delete `Sources/MeetingBarCore/RawEvent.swift`, `Tests/MeetingBarCoreTests/RawEventTests.swift`
- Delete `Sources/MeetingBarCore/PKCE.swift`, `Tests/MeetingBarCoreTests/PKCETests.swift`

`CalendarEvent`: `id: String`, `title: String?`, `start: Date?`, `end: Date?`,
`isAllDay: Bool`, `location: String?`, `notes: String?`, `conferenceURLs: [String]`,
`isAccepted: Bool` (public memberwise init).

`ZoomLinkExtractor.zoomURL(for: CalendarEvent)`: check `conferenceURLs` → `location` →
`notes` with the existing regex.

`MeetingFilter.eligible(_ events: [CalendarEvent], now:, window:)`: guard `!isAllDay`,
non-nil `start`/`end`, has Zoom link, `isAccepted`, `end > now`, `start < now+window`;
map to `Meeting`; sort by start. (Acceptance/all-day are now inputs on `CalendarEvent`,
resolved by the adapter — the filter no longer parses attendees.)

Expected core suite after P1: ZoomLinkExtractor (5) + MeetingFilter (~4) + Countdown (5)
+ Smoke (1) = ~15 tests, all green. Commit `refactor: core operates on source-neutral CalendarEvent`.

## Task P2: Replace the Google source layer with EventKit

**Files (in `MeetingBar/`):**
- Rewrite `Package.swift` — `platforms: [.macOS(.v14)]`; add executable `linkerSettings`
  embedding `Sources/MeetingBar/Info.plist` via `-sectcreate __TEXT __info_plist`.
- Create `Sources/MeetingBar/Info.plist` — `NSCalendarsFullAccessUsageDescription`,
  `NSCalendarsUsageDescription`, `CFBundleIdentifier`, `CFBundleName`, `LSUIElement`.
- Create `Sources/MeetingBarKit/EventKitClient.swift` — `@MainActor ObservableObject`:
  publishes `EKAuthorizationStatus`, `requestAccess()` via `requestFullAccessToEvents`,
  `fetchUpcoming(now:window:) -> [CalendarEvent]` over all calendars, and a static
  `adapt(_ EKEvent) -> CalendarEvent` (resolves accepted from the current-user participant;
  `url` → `conferenceURLs`).
- Rewrite `Sources/MeetingBarKit/MeetingBarApp.swift` — `EventKitClient` replaces
  `AuthManager`; `DropdownView` shows Enable-Access / denied-hint / meeting states; wire
  the ViewModel's fetch to `EventKitClient.fetchUpcoming` + `MeetingFilter.eligible`;
  initial wire via `.task` on the label content, re-wire via `.onChange(of: status)`.
- Delete `AuthManager.swift`, `LoopbackListener.swift`, `CalendarClient.swift`,
  `TokenStore.swift`, `Config.swift`, and tests `CalendarClientTests.swift`,
  `LoopbackListenerTests.swift`.

Build the whole change before committing (the intermediate state won't compile). After P2:
`cd MeetingBar && swift build && swift test` green (MenuBarViewModelTests, 2). `swift run`
launches Dock-less without crashing. Commit `feat: read calendar via EventKit`.

## Task P3: Review the pivot (spec + quality). Then Task P4: user verification.

---

## Definition of Done

- `cd MeetingBarCore && swift test` — core tests green (~15 after the pivot).
- `cd MeetingBar && swift test` — MenuBarViewModel tests green.
- `cd MeetingBar && swift run` launches a Dock-less menu bar app and triggers the macOS
  Calendar permission prompt on first Enable.
- Manual: granting access works; an eligible Zoom meeting shows as `Title · countdown`;
  Join opens Zoom; non-Zoom / all-day / not-accepted / >6h events stay hidden; idle shows
  only the faint icon.
