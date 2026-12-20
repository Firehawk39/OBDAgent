import Foundation

/// Single source of truth partitioning supported standard Mode 01 PIDs into
/// the fast and slow polling lanes.
///
/// Invariants:
/// - `fast` and `slow` are always disjoint.
/// - Only PIDs whose profile schedule policy has `tier == .fast` enter `fast`,
///   capped at `maxFastLanePIDs` so thermal/environmental sensors never crowd
///   out latency-critical gauges.
/// - Every remaining eligible PID (either all `allStd` when `demandedIDs` is
///   `nil`, or those in `coreIDs ∪ demandedIDs` when smart sensor polling is
///   active) is placed in `slow` so no demanded or core sensor is ever dropped.
public struct StandardPIDLanePlan: Equatable {
    public let fast: [OBDPIDDefinition]
    public let slow: [OBDPIDDefinition]

    public var fastIDs: Set<UInt8> { Set(fast.map(\.id)) }
    public var slowIDs: Set<UInt8> { Set(slow.map(\.id)) }

    public init(fast: [OBDPIDDefinition], slow: [OBDPIDDefinition]) {
        self.fast = fast
        self.slow = slow
    }

    public static func resolve(
        allStd: [OBDPIDDefinition],
        profile: SessionProfile,
        demandedIDs: Set<UInt8>?,
        coreIDs: Set<UInt8>,
        maxFastLanePIDs: Int
    ) -> StandardPIDLanePlan {
        let cap = max(0, maxFastLanePIDs)
        let fast = Array(allStd.filter { pid in
            let requestID = PIDRegistry.lookupKeys[pid.id] ?? String(format: "STD_%02X", pid.id)
            return profile.schedulePolicy(for: requestID, command: pid.command)?.tier == .fast
        }.prefix(cap))
        let assignedFastIDs = Set(fast.map(\.id))
        let slow = allStd.filter { pid in
            guard !assignedFastIDs.contains(pid.id) else { return false }
            guard let demandedIDs else { return true }
            return coreIDs.contains(pid.id) || demandedIDs.contains(pid.id)
        }
        return StandardPIDLanePlan(fast: fast, slow: slow)
    }
}
