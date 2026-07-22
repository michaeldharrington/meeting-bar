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
