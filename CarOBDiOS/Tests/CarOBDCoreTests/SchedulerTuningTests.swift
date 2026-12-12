import XCTest
@testable import CarOBDCore

final class SchedulerTuningTests: XCTestCase {
    func testDefaultsMatchCurrentScheduler() {
        let tuning = SchedulerTuning.default
        XCTAssertEqual(tuning.heroSecondaryEveryCycles, 2)
        XCTAssertEqual(tuning.fastBatchTimeoutScale, 1.0, accuracy: 0.0001)
        XCTAssertEqual(tuning.fastFallbackRequestTimeoutSeconds, 0.4, accuracy: 0.0001)
        XCTAssertEqual(tuning.slowTickMsOverride, 0)
        XCTAssertEqual(tuning.slowRequestTimeoutSeconds, 0.8, accuracy: 0.0001)
        XCTAssertEqual(tuning.slowFallbackTimeoutSeconds, 0.4, accuracy: 0.0001)
        XCTAssertEqual(tuning.slowSecondaryLimit, 6)
        XCTAssertEqual(tuning.customRequestTimeoutSeconds, 0.8, accuracy: 0.0001)
        XCTAssertEqual(tuning.demandedCustomTickInterval, 3)
        XCTAssertEqual(tuning.coolantIntervalTicks, 3)
    }

    func testSanitizedClampsUnsafeValues() {
        let tuning = SchedulerTuning(
            heroSecondaryEveryCycles: -4,
            fastBatchTimeoutScale: 99,
            fastFallbackRequestTimeoutSeconds: -1,
            slowTickMsOverride: 50,
            slowRequestTimeoutSeconds: 99,
            slowFallbackTimeoutSeconds: -1,
            slowSecondaryLimit: 99,
            customRequestTimeoutSeconds: 99,
            demandedCustomTickInterval: -3,
            coolantIntervalTicks: 99
        )
        let safe = tuning.sanitized()
        XCTAssertEqual(safe.heroSecondaryEveryCycles, 1)
        XCTAssertEqual(safe.fastBatchTimeoutScale, 1.5, accuracy: 0.0001)
        XCTAssertEqual(safe.fastFallbackRequestTimeoutSeconds, 0.15, accuracy: 0.0001)
        XCTAssertEqual(safe.slowTickMsOverride, 300)
        XCTAssertEqual(safe.slowRequestTimeoutSeconds, 2.0, accuracy: 0.0001)
        XCTAssertEqual(safe.slowFallbackTimeoutSeconds, 0.1, accuracy: 0.0001)
        XCTAssertEqual(safe.slowSecondaryLimit, 6)
        XCTAssertEqual(safe.customRequestTimeoutSeconds, 2.0, accuracy: 0.0001)
        XCTAssertEqual(safe.demandedCustomTickInterval, 1)
        XCTAssertEqual(safe.coolantIntervalTicks, 30)
    }

    func testSanitizedRejectsNonFiniteDoubles() {
        var tuning = SchedulerTuning.default
        tuning.fastBatchTimeoutScale = .nan
        tuning.fastFallbackRequestTimeoutSeconds = .infinity
        tuning.slowRequestTimeoutSeconds = .nan
        let safe = tuning.sanitized()
        XCTAssertEqual(safe.fastBatchTimeoutScale, 0.5, accuracy: 0.0001)
        XCTAssertEqual(safe.fastFallbackRequestTimeoutSeconds, 0.15, accuracy: 0.0001)
        XCTAssertEqual(safe.slowRequestTimeoutSeconds, 0.3, accuracy: 0.0001)
    }

    func testOlderSavedSettingsDecodeWithSchedulerDefaults() throws {
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded.schedulerTuning, .default)
    }

    func testSchedulerTuningRoundTrip() throws {
        var settings = AppSettings()
        settings.schedulerTuning.heroSecondaryEveryCycles = 3
        settings.schedulerTuning.coolantIntervalTicks = 6
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        XCTAssertEqual(decoded.schedulerTuning.heroSecondaryEveryCycles, 3)
        XCTAssertEqual(decoded.schedulerTuning.coolantIntervalTicks, 6)
    }
}
