import XCTest
@testable import MeetingBarCore

final class ZoomLinkExtractorTests: XCTestCase {
    private func event(location: String? = nil,
                       notes: String? = nil,
                       conferenceURL: String? = nil) -> CalendarEvent {
        CalendarEvent(
            id: "x", title: "Meeting", start: Date(), end: Date(), isAllDay: false,
            location: location, notes: notes,
            conferenceURLs: conferenceURL.map { [$0] } ?? [],
            isAccepted: true
        )
    }

    func testPrefersConferenceLinks() {
        let e = event(location: "https://acme.zoom.us/j/111", conferenceURL: "https://acme.zoom.us/j/222")
        XCTAssertEqual(ZoomLinkExtractor.zoomURL(for: e)?.absoluteString, "https://acme.zoom.us/j/222")
    }

    func testFallsBackToLocation() {
        let e = event(location: "https://acme.zoom.us/j/111")
        XCTAssertEqual(ZoomLinkExtractor.zoomURL(for: e)?.absoluteString, "https://acme.zoom.us/j/111")
    }

    func testFallsBackToNotes() {
        let e = event(notes: "Join here: https://acme.zoom.us/j/333?pwd=abc please")
        XCTAssertEqual(ZoomLinkExtractor.zoomURL(for: e)?.absoluteString, "https://acme.zoom.us/j/333?pwd=abc")
    }

    func testAcceptsPersonalAndWebinarLinks() {
        XCTAssertNotNil(ZoomLinkExtractor.zoomURL(for: event(location: "https://zoom.us/my/michael")))
        XCTAssertNotNil(ZoomLinkExtractor.zoomURL(for: event(location: "https://acme.zoom.us/w/444")))
    }

    func testRejectsNonZoom() {
        XCTAssertNil(ZoomLinkExtractor.zoomURL(for: event(location: "https://meet.google.com/abc-defg-hij")))
        XCTAssertNil(ZoomLinkExtractor.zoomURL(for: event(notes: "no link here")))
        XCTAssertNil(ZoomLinkExtractor.zoomURL(for: event()))
    }

    func testRejectsLookalikeDomains() {
        XCTAssertNil(ZoomLinkExtractor.zoomURL(for: event(location: "https://evilzoom.us/j/1")))
        XCTAssertNil(ZoomLinkExtractor.zoomURL(for: event(location: "https://notzoom.us/j/1")))
        XCTAssertNil(ZoomLinkExtractor.zoomURL(for: event(location: "https://zoom.us.evil.com/j/1")))
    }

    func testAcceptsRealZoomHosts() {
        XCTAssertEqual(ZoomLinkExtractor.zoomURL(for: event(location: "https://zoom.us/j/1"))?.host, "zoom.us")
        XCTAssertEqual(ZoomLinkExtractor.zoomURL(for: event(location: "https://acme.zoom.us/j/2"))?.host, "acme.zoom.us")
    }
}
