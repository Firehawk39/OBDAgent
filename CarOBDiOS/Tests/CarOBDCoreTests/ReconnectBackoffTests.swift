import XCTest
@testable import CarOBDCore

final class ReconnectBackoffTests: XCTestCase {
    func testExponentialBackoffCapsAndReset() {
        var backoff = ReconnectBackoff(baseDelaySeconds: 5, maxDelaySeconds: 300)
        XCTAssertEqual(backoff.attempts, 0)

        XCTAssertEqual(backoff.nextDelaySeconds(), 5, accuracy: 0.001)
        XCTAssertEqual(backoff.attempts, 1)
        XCTAssertEqual(backoff.nextDelaySeconds(), 10, accuracy: 0.001)
        XCTAssertEqual(backoff.nextDelaySeconds(), 20, accuracy: 0.001)
        XCTAssertEqual(backoff.nextDelaySeconds(), 40, accuracy: 0.001)
        XCTAssertEqual(backoff.nextDelaySeconds(), 80, accuracy: 0.001)
        XCTAssertEqual(backoff.nextDelaySeconds(), 160, accuracy: 0.001)
        XCTAssertEqual(backoff.nextDelaySeconds(), 300, accuracy: 0.001)
        XCTAssertEqual(backoff.nextDelaySeconds(), 300, accuracy: 0.001)
        XCTAssertEqual(backoff.peekDelaySeconds, 300, accuracy: 0.001)

        backoff.reset()
        XCTAssertEqual(backoff.attempts, 0)
        XCTAssertEqual(backoff.nextDelaySeconds(), 5, accuracy: 0.001)
    }

    func testMinimumsAndSmallCap() {
        var backoff = ReconnectBackoff(baseDelaySeconds: 0, maxDelaySeconds: 0)
        // Constructor clamps the floor; cap must never go below base.
        XCTAssertEqual(backoff.nextDelaySeconds(), 0.1, accuracy: 0.001)
        XCTAssertEqual(backoff.nextDelaySeconds(), 0.1, accuracy: 0.001)

        var capped = ReconnectBackoff(baseDelaySeconds: 5, maxDelaySeconds: 6)
        XCTAssertEqual(capped.nextDelaySeconds(), 5, accuracy: 0.001)
        XCTAssertEqual(capped.nextDelaySeconds(), 6, accuracy: 0.001)
        XCTAssertEqual(capped.nextDelaySeconds(), 6, accuracy: 0.001)
    }

    func testNextAttemptDateUsesDelay() {
        var backoff = ReconnectBackoff(baseDelaySeconds: 5, maxDelaySeconds: 300)
        let now = Date(timeIntervalSince1970: 1_000)
        let when = backoff.nextAttemptDate(now: now)
        XCTAssertEqual(when.timeIntervalSince1970, 1_005, accuracy: 0.001)
    }
}
