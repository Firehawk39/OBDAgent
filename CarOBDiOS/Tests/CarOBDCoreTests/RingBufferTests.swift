import XCTest
@testable import CarOBDCore

final class RingBufferTests: XCTestCase {
    func testAppendAndOrder() {
        var ring = RingBuffer<Int>(capacity: 3)
        XCTAssertTrue(ring.isEmpty)
        ring.append(1)
        ring.append(2)
        XCTAssertEqual(ring.values, [1, 2])
        XCTAssertEqual(ring.last, 2)
    }

    func testWrapDropsOldest() {
        var ring = RingBuffer<Int>(capacity: 3)
        for value in 1...5 { ring.append(value) }
        XCTAssertEqual(ring.values, [3, 4, 5])
        XCTAssertEqual(ring.values.count, 3)
        XCTAssertEqual(ring.last, 5)
    }

    func testRemoveAll() {
        var ring = RingBuffer<String>(capacity: 2)
        ring.append("a")
        ring.append("b")
        ring.removeAll()
        XCTAssertTrue(ring.isEmpty)
        XCTAssertEqual(ring.values, [])
        ring.append("c")
        XCTAssertEqual(ring.values, ["c"])
    }

    func testCapacityFloor() {
        let ring = RingBuffer<Int>(capacity: 0)
        XCTAssertEqual(ring.capacity, 1)
    }
}
