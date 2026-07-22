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
