import XCTest
@testable import CarOBDCore

final class GaugeMotionTests: XCTestCase {
    func testCriticalDamping() {
        XCTAssertEqual(GaugeMath.criticallyDamped(stiffness: 100), 20, accuracy: 0.0001)
        XCTAssertEqual(GaugeMath.criticallyDamped(stiffness: 0), 0, accuracy: 0.0001)
    }

    func testConvergesWithoutOvershoot() {
        var spring = SpringChannel(value: 0, target: 0, stiffness: 170)
        spring.setTarget(1)
        let dt = 1.0 / 60.0
        for _ in 0..<300 {
            spring.advance(dt: dt)
            XCTAssertLessThanOrEqual(spring.value, 1.0 + 0.01, "critically damped spring overshot")
        }
        XCTAssertEqual(spring.value, 1.0, accuracy: 0.001)
        XCTAssertTrue(spring.isSettled())
    }

    func testSettleSnapsExactly() {
        var spring = SpringChannel(value: 0, target: 5, stiffness: 200)
        for _ in 0..<600 { spring.advance(dt: 1.0 / 60.0) }
        XCTAssertEqual(spring.value, 5.0, accuracy: 1e-9)
        XCTAssertEqual(spring.velocity, 0, accuracy: 1e-9)
    }

    func testMaxSlewLimitsRate() {
        var spring = SpringChannel(value: 0, target: 100, stiffness: 170)
        spring.advance(dt: 1.0 / 60.0, maxSlew: 10)
        let maxExpected = 10.0 / 60.0 + 0.01
        XCTAssertLessThanOrEqual(spring.value, maxExpected)
    }

    func testZeroDeltaIsNoOp() {
        var spring = SpringChannel(value: 3, target: 10, stiffness: 100)
        spring.advance(dt: 0)
        XCTAssertEqual(spring.value, 3, accuracy: 1e-9)
        XCTAssertEqual(spring.velocity, 0, accuracy: 1e-9)
    }

    func testSnapTo() {
        var spring = SpringChannel(value: 1, target: 2, stiffness: 100)
        spring.snap(to: 9)
        XCTAssertEqual(spring.value, 9)
        XCTAssertEqual(spring.target, 9)
        XCTAssertEqual(spring.velocity, 0)
    }

    func testClampSlew() {
        XCTAssertEqual(GaugeMath.clampSlew(dt: 1, from: 0, to: 100, maxSlew: 10), 10)
        XCTAssertEqual(GaugeMath.clampSlew(dt: 1, from: 0, to: -100, maxSlew: 10), -10)
        XCTAssertEqual(GaugeMath.clampSlew(dt: 1, from: 0, to: 5, maxSlew: 10), 5)
        XCTAssertEqual(GaugeMath.clampSlew(dt: 0, from: 0, to: 100, maxSlew: 10), 100)
    }
}
