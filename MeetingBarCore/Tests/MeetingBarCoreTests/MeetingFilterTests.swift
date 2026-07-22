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
