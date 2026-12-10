import XCTest
@testable import CarOBDCore

final class TelemetryReadoutTests: XCTestCase {
    func testGateFirstEmitAndInterval() {
        var gate = ReadoutGate(minInterval: 0.1)
        let t0 = Date(timeIntervalSince1970: 0)
        XCTAssertFalse(gate.shouldEmit(at: t0), "nothing pending")

        gate.markPending()
        XCTAssertTrue(gate.shouldEmit(at: t0))
        gate.didEmit(at: t0)
        XCTAssertFalse(gate.pending)

        gate.markPending()
        XCTAssertFalse(gate.shouldEmit(at: t0.addingTimeInterval(0.05)))
        XCTAssertTrue(gate.shouldEmit(at: t0.addingTimeInterval(0.1)))
        gate.didEmit(at: t0.addingTimeInterval(0.1))
    }

    func testForceAlwaysEmits() {
        var gate = ReadoutGate(minInterval: 10)
        let t0 = Date(timeIntervalSince1970: 0)
        gate.markPending()
        XCTAssertTrue(gate.shouldEmit(at: t0))
        gate.didEmit(at: t0)

        XCTAssertTrue(gate.shouldEmit(at: t0, force: true))
    }

    func testDropCounterAndReset() {
        var gate = ReadoutGate(minInterval: 1)
        gate.didDrop()
        gate.didDrop()
        XCTAssertEqual(gate.dropped, 2)
        gate.reset()
        XCTAssertEqual(gate.dropped, 0)
        XCTAssertNil(gate.lastEmit)
        XCTAssertFalse(gate.pending)
    }

    func testReadoutValueStaleness() {
        let now = Date(timeIntervalSince1970: 100)
        let fresh = ReadoutValue(raw: 1, text: "1", unit: "rpm", updatedAt: now)
        XCTAssertFalse(fresh.isStale(now: now.addingTimeInterval(1), window: 2))
        XCTAssertTrue(fresh.isStale(now: now.addingTimeInterval(3), window: 2))
    }

    func testDeadbandOnlyEmitsOnTextChange() {
        let now = Date(timeIntervalSince1970: 0)
        let a = ReadoutValue(raw: 1000, text: "1000", unit: "rpm", updatedAt: now)
        let b = ReadoutValue(raw: 1000.4, text: "1000", unit: "rpm", updatedAt: now)
        let c = ReadoutValue(raw: 1001, text: "1001", unit: "rpm", updatedAt: now)

        XCTAssertFalse(ReadoutDeadband.changed(a, b))
        XCTAssertTrue(ReadoutDeadband.changed(a, c))
        XCTAssertTrue(ReadoutDeadband.changed(nil, a))
    }
}
