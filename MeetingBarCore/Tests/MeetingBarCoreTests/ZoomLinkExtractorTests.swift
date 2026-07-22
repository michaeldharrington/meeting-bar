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
