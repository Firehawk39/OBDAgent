import Foundation

public enum SensorFreshness: String, Codable, Sendable {
    case fresh
    case stale
}

public enum SensorDataStatus: String, Codable, Sendable {
    case fresh
    case stale
    case unavailable
    case error
}

public struct SensorValue: Codable, Hashable, Sendable {
    public let value: Double
    public let updatedAt: Date
    public let lifetimeSeconds: TimeInterval

    public init(value: Double, updatedAt: Date, lifetimeSeconds: TimeInterval) {
        self.value = value
        self.updatedAt = updatedAt
        self.lifetimeSeconds = max(0, lifetimeSeconds)
    }

    public func freshness(at date: Date = Date()) -> SensorFreshness {
        date.timeIntervalSince(updatedAt) <= lifetimeSeconds ? .fresh : .stale
    }
}

public struct SensorTextValue: Codable, Hashable, Sendable {
    public let value: String
    public let updatedAt: Date
    public let lifetimeSeconds: TimeInterval

    public init(value: String, updatedAt: Date, lifetimeSeconds: TimeInterval) {
        self.value = value
        self.updatedAt = updatedAt
        self.lifetimeSeconds = max(0, lifetimeSeconds)
    }

    public func freshness(at date: Date = Date()) -> SensorFreshness {
        date.timeIntervalSince(updatedAt) <= lifetimeSeconds ? .fresh : .stale
    }
}

/// Immutable point-in-time view shared by charts, recording, and remote tools.
public struct OBDDataSnapshot: Codable, Sendable {
    public let generation: Int
    public let committedAt: Date
    public let values: [String: SensorValue]
    public let textValues: [String: SensorTextValue]
    public let statuses: [String: SensorDataStatus]

    public init(generation: Int, committedAt: Date, values: [String: SensorValue],
                textValues: [String: SensorTextValue] = [:],
                statuses: [String: SensorDataStatus] = [:]) {
        self.generation = generation
        self.committedAt = committedAt
        self.values = values
        self.textValues = textValues
        self.statuses = statuses
    }

    public func status(for key: String, at date: Date = Date()) -> SensorDataStatus {
        if let status = statuses[key] { return status }
        if let value = values[key] { return value.freshness(at: date) == .fresh ? .fresh : .stale }
        if let value = textValues[key] { return value.freshness(at: date) == .fresh ? .fresh : .stale }
        return .unavailable
    }

    public static let empty = OBDDataSnapshot(generation: 0, committedAt: .distantPast, values: [:])
}
