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
