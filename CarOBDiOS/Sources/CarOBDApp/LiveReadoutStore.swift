import SwiftUI
import CarOBDCore

/// A single immutable snapshot of all live telemetry.
/// Emitted once per UI readout tick (max 10 Hz).
public struct LiveDashboardSnapshot: Sendable, Equatable {
    public let values: [UInt8: Double]
    public let customValues: [String: Double]
    public let customTextValues: [String: String]
    public let calculated: CalculatedSensorSnapshot
    public let histories: [String: [Double]]
    public let statuses: [String: SensorDataStatus]
    public let timestamp: Date
    public let generation: Int

    public static let empty = LiveDashboardSnapshot(
        values: [:],
        customValues: [:],
        customTextValues: [:],
        calculated: CalculatedSensorSnapshot(),
        histories: [:],
        statuses: [:],
        timestamp: Date(timeIntervalSince1970: 0),
        generation: 0
    )
}

/// Dedicated high-frequency store for the Live Dashboard.
///
/// Prevents the root `OBDViewModel` from invalidating the entire app hierarchy
/// (tabs, headers, settings) on every OBD poll cycle. Only Live Dashboard pages
/// subscribe to this store.
@MainActor
public final class LiveReadoutStore: ObservableObject {
    @Published public private(set) var snapshot: LiveDashboardSnapshot = .empty

    /// Instrumentation for the Performance HUD
    @Published public private(set) var publishesPerSecond: Double = 0
    @Published public private(set) var lastPublishIntervalMs: Int = 0
    
    private var lastPublishAt: Date = .distantPast
    private var publishCount: Int = 0
    private var lastStatsResetAt: Date = Date()

    public init() {}

    public func update(
        values: [UInt8: Double],
        customValues: [String: Double],
        customTextValues: [String: String],
        calculated: CalculatedSensorSnapshot,
        histories: [String: [Double]],
        statuses: [String: SensorDataStatus],
        generation: Int
    ) {
        let now = Date()
        if lastPublishAt != .distantPast {
            lastPublishIntervalMs = Int(now.timeIntervalSince(lastPublishAt) * 1000)
        }
        
        snapshot = LiveDashboardSnapshot(
            values: values,
            customValues: customValues,
            customTextValues: customTextValues,
            calculated: calculated,
            histories: histories,
            statuses: statuses,
            timestamp: now,
            generation: generation
        )
        
        lastPublishAt = now
        publishCount += 1
        
        let statsInterval = now.timeIntervalSince(lastStatsResetAt)
        if statsInterval >= 1.0 {
            publishesPerSecond = Double(publishCount) / statsInterval
            publishCount = 0
            lastStatsResetAt = now
        }
    }
}
