import XCTest
@testable import CarOBDCore

final class ConnectionStageTests: XCTestCase {
    func testProgressIsMonotonicAcrossHappyPath() {
        let stages: [ConnectionStage] = [
            .idle,
            .bluetoothScan,
            .bluetoothConnecting,
            .elmInit,
            .pidCacheHit,
            .pidScan(progress: 1),
            .ecuProbe,
            .vinFetch,
            .live
        ]
        var last = -1.0
        for stage in stages {
            XCTAssertGreaterThanOrEqual(stage.progress, last)
            last = stage.progress
        }
        XCTAssertEqual(ConnectionStage.live.progress, 1)
        XCTAssertEqual(ConnectionStage.idle.progress, 0)
    }

    func testPidScanProgressClamps() {
        XCTAssertEqual(ConnectionStage.pidScan(progress: -1).progress, 0.36, accuracy: 0.0001)
        XCTAssertEqual(ConnectionStage.pidScan(progress: 2).progress, 0.60, accuracy: 0.0001)
    }

    func testStepStatesDuringConnect() {
        let stage = ConnectionStage.pidScan(progress: 0.5)
        XCTAssertEqual(stage.state(for: .link), .done)
        XCTAssertEqual(stage.state(for: .elmInit), .done)
        XCTAssertEqual(stage.state(for: .pids), .current)
        XCTAssertEqual(stage.state(for: .ecus), .pending)
        XCTAssertEqual(stage.state(for: .live), .pending)
    }

    func testLiveMarksEverythingDone() {
        for step in ConnectionStep.allCases {
            XCTAssertEqual(ConnectionStage.live.state(for: step), .done)
        }
        XCTAssertFalse(ConnectionStage.live.isInProgress)
    }

    func testFailureMarksActiveStepFailed() {
        let stage = ConnectionStage.failed(stage: "ECU probe", step: ConnectionStep.ecus.rawValue, message: "No response")
        XCTAssertTrue(stage.isFailure)
        XCTAssertFalse(stage.isInProgress)
        XCTAssertEqual(stage.activeStep, ConnectionStep.ecus.rawValue)
        XCTAssertEqual(stage.state(for: .link), .done)
        XCTAssertEqual(stage.state(for: .ecus), .failed)
        XCTAssertEqual(stage.state(for: .live), .pending)
        XCTAssertEqual(stage.detail, "No response")
    }

    func testRelinkingReportsAttempt() {
        let stage = ConnectionStage.relinking(attempt: 3)
        XCTAssertTrue(stage.isRelinking)
        XCTAssertTrue(stage.isInProgress)
        XCTAssertTrue(stage.title.contains("3"))
        XCTAssertEqual(stage.progress, 0)
    }
}
