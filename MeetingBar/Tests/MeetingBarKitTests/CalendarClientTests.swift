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
