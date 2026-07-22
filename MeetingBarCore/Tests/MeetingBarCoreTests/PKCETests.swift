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
