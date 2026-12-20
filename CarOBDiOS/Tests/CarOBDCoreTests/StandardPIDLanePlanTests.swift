import XCTest
@testable import CarOBDCore

final class StandardPIDLanePlanTests: XCTestCase {
    private let coreIDs: Set<UInt8> = [0x05, 0x0F, 0x33, 0x42, 0x44]
    private let profile = SessionProfile.hyundaiI20BI3

    func testCockpitDemandNeverDropsIntakeAirOrSlowSensors() {
        let cockpitDemand: Set<UInt8> = [0x0D, 0x0C, 0x04, 0x49, 0x05, 0x42, 0x0F, 0x33, 0x0B]
        let plan = StandardPIDLanePlan.resolve(
            allStd: PIDRegistry.standardPIDs,
            profile: profile,
            demandedIDs: cockpitDemand,
            coreIDs: coreIDs,
            maxFastLanePIDs: 6
        )

        XCTAssertTrue(plan.fastIDs.isDisjoint(with: plan.slowIDs))
        XCTAssertEqual(plan.fastIDs, [0x0B, 0x0C, 0x0D, 0x04, 0x49])
        XCTAssertTrue(plan.slowIDs.isSuperset(of: [0x05, 0x0F, 0x33, 0x42]))
        XCTAssertTrue(plan.fastIDs.union(plan.slowIDs).isSuperset(of: cockpitDemand.union(coreIDs)))
    }

    func testTrackDemandKeepsIntakeAirInSlowLaneAndFastLaneFocused() {
        let trackDemand: Set<UInt8> = [0x0C, 0x0D, 0x49, 0x05, 0x04, 0x0F, 0x33, 0x0B]
        let plan = StandardPIDLanePlan.resolve(
            allStd: PIDRegistry.standardPIDs,
            profile: profile,
            demandedIDs: trackDemand,
            coreIDs: coreIDs,
            maxFastLanePIDs: 6
        )

        XCTAssertTrue(plan.fastIDs.isDisjoint(with: plan.slowIDs))
        XCTAssertEqual(plan.fastIDs, [0x0B, 0x0C, 0x0D, 0x04, 0x49])
        XCTAssertTrue(plan.slowIDs.contains(0x0F))
        XCTAssertTrue(plan.slowIDs.contains(0x05))
        XCTAssertTrue(plan.slowIDs.contains(0x33))
        XCTAssertTrue(plan.fastIDs.union(plan.slowIDs).isSuperset(of: trackDemand.union(coreIDs)))
    }

    func testFullScopeCoversAllStandardPIDsWithoutOverlap() {
        let plan = StandardPIDLanePlan.resolve(
            allStd: PIDRegistry.standardPIDs,
            profile: profile,
            demandedIDs: nil,
            coreIDs: coreIDs,
            maxFastLanePIDs: 6
        )
        let allIDs = Set(PIDRegistry.standardPIDs.map(\.id))

        XCTAssertTrue(plan.fastIDs.isDisjoint(with: plan.slowIDs))
        XCTAssertEqual(plan.fastIDs.union(plan.slowIDs), allIDs)
    }

    func testFastCapOverflowDemotedToSlowLaneInsteadOfDropped() {
        let demand: Set<UInt8> = [0x04, 0x0B, 0x0C, 0x0D, 0x49, 0x0F]
        let plan = StandardPIDLanePlan.resolve(
            allStd: PIDRegistry.standardPIDs,
            profile: profile,
            demandedIDs: demand,
            coreIDs: [],
            maxFastLanePIDs: 3
        )

        XCTAssertEqual(plan.fast.count, 3)
        XCTAssertTrue(plan.fastIDs.isDisjoint(with: plan.slowIDs))
        XCTAssertTrue(plan.fastIDs.union(plan.slowIDs).isSuperset(of: demand))
        XCTAssertTrue(plan.slowIDs.contains(0x0F))
    }
}
