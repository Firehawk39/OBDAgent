import XCTest
@testable import CarOBDCore

final class ActiveTripTrackerTests: XCTestCase {
    func testLongTripCompactsInsteadOfDroppingTailAndPreservesLatePeak() {
        var tracker = ActiveTripTracker()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        tracker.start(at: start, startPlace: "Start")

        // Simulate a 105-minute drive with 2-second samples (3,150 ticks > 1,800 cap)
        for sec in stride(from: 0, through: 6300, by: 2) {
            let t = start.addingTimeInterval(Double(sec))
            // Replicate the real 2026-12-20 highway pull around 90.8 min (5,448 s)
            let isPull = (sec >= 5444 && sec <= 5450)
            let speed = isPull ? 119.78 : 55.0
            let rpm = isPull ? 6353.0 : 2200.0
            tracker.update(
                obdSpeedKmh: speed,
                gpsSpeedKmh: speed,
                rpm: rpm,
                fuelRateLh: 5.0,
                boostPsi: isPull ? 14.0 : 0.0,
                coolantC: 90.0,
                oilTempC: 98.0,
                latitude: 28.4,
                longitude: 77.3,
                altitudeMeters: 205.0,
                throttlePct: isPull ? 100.0 : 25.0,
                at: t
            )
        }

        let record = tracker.finish(at: start.addingTimeInterval(6300), fuelPricePerLiter: 103.0)
        XCTAssertNotNil(record)
        guard let record else { return }

        XCTAssertLessThanOrEqual(record.telemetryPoints.count, 1800)
        XCTAssertGreaterThanOrEqual(record.telemetryPoints.last?.timeOffsetSec ?? 0, 6290)
        XCTAssertEqual(record.telemetryPoints.map(\.speedKmh).max() ?? 0, record.maxSpeedKmh, accuracy: 0.01)
        XCTAssertEqual(record.telemetryPoints.map(\.rpm).max() ?? 0, record.maxRPM, accuracy: 0.01)
        XCTAssertEqual(record.maxSpeedKmh, 119.78, accuracy: 0.01)
        XCTAssertEqual(record.maxRPM, 6353.0, accuracy: 0.1)
    }

    func testBetweenSamplePeakIsCapturedInTelemetryPoints() {
        var tracker = ActiveTripTracker()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        tracker.start(at: start, startPlace: "Start")

        tracker.update(
            obdSpeedKmh: 60, gpsSpeedKmh: 60, rpm: 2500, fuelRateLh: 4,
            boostPsi: 0, coolantC: 88, oilTempC: 92,
            latitude: nil, longitude: nil, altitudeMeters: nil, throttlePct: 20,
            at: start
        )
        // Brief peak 0.5 s later (before next 2.0 s interval)
        tracker.update(
            obdSpeedKmh: 82, gpsSpeedKmh: 82, rpm: 4800, fuelRateLh: 9,
            boostPsi: 10, coolantC: 88, oilTempC: 93,
            latitude: nil, longitude: nil, altitudeMeters: nil, throttlePct: 80,
            at: start.addingTimeInterval(0.5)
        )

        let record = tracker.finish(at: start.addingTimeInterval(1.0), fuelPricePerLiter: 103.0)
        XCTAssertEqual(record?.telemetryPoints.map(\.speedKmh).max() ?? 0, 82, accuracy: 0.01)
        XCTAssertEqual(record?.telemetryPoints.map(\.rpm).max() ?? 0, 4800, accuracy: 0.1)
    }

    func testWithFuelPriceRecalculatesCost() {
        var tracker = ActiveTripTracker()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        tracker.start(at: start)
        tracker.update(
            obdSpeedKmh: 40, gpsSpeedKmh: 40, rpm: 2000, fuelRateLh: 3.6,
            boostPsi: 0, coolantC: 85, oilTempC: 90,
            latitude: nil, longitude: nil, altitudeMeters: nil,
            at: start
        )
        tracker.update(
            obdSpeedKmh: 40, gpsSpeedKmh: 40, rpm: 2000, fuelRateLh: 3.6,
            boostPsi: 0, coolantC: 85, oilTempC: 90,
            latitude: nil, longitude: nil, altitudeMeters: nil,
            at: start.addingTimeInterval(10.0)
        )
        guard let original = tracker.finish(at: start.addingTimeInterval(10.0), fuelPricePerLiter: 100.0) else {
            return XCTFail("Expected TripRecord")
        }
        let updated = original.withFuelPrice(103.0)
        XCTAssertEqual(updated.fuelCost, original.fuelUsedLiters * 103.0, accuracy: 0.0001)
    }
}
