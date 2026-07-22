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
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let list = try decoder.decode(RawEventList.self, from: json)
        XCTAssertEqual(list.items.count, 2)

        let first = list.items[0]
        XCTAssertEqual(first.id, "abc")
        XCTAssertEqual(first.summary, "Design Review")
        XCTAssertNotNil(first.start.dateTime)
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
