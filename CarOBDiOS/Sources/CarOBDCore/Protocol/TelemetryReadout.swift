import Foundation

/// Rate limiter for UI publication.
///
/// Latest-wins: callers stage a value and ask `shouldEmit`; if the interval has
/// not elapsed the snapshot is simply skipped (the next emit carries the newest
/// value). Nothing is queued, so a slow consumer can never build a backlog.
public struct ReadoutGate: Sendable, Equatable {
    public let minInterval: TimeInterval
    public private(set) var lastEmit: Date?
    public private(set) var pending = false
    public private(set) var dropped = 0

    public init(minInterval: TimeInterval = 0.1) {
        self.minInterval = max(0.001, minInterval)
    }

    public mutating func markPending() {
        pending = true
    }

    public mutating func shouldEmit(at now: Date = Date(), force: Bool = false) -> Bool {
        guard pending || force else { return false }
        if force { return true }
        guard let lastEmit else { return true }
        return now.timeIntervalSince(lastEmit) >= minInterval
    }

    public mutating func didEmit(at now: Date = Date()) {
        lastEmit = now
        pending = false
    }

    /// Records that a ready snapshot was skipped. Useful for diagnostics.
    public mutating func didDrop() {
        dropped += 1
    }

    public mutating func reset() {
        lastEmit = nil
        pending = false
        dropped = 0
    }
}

/// A pre-formatted value for the UI.
///
/// `text` is computed once at publish time so views never run `String(format:)`
/// per frame and numeric text never animates.
public struct ReadoutValue: Sendable, Equatable {
    public let raw: Double
    public let text: String
    public let unit: String
    public let updatedAt: Date

    public init(raw: Double, text: String, unit: String, updatedAt: Date = Date()) {
        self.raw = raw
        self.text = text
        self.unit = unit
        self.updatedAt = updatedAt
    }

    public func isStale(now: Date = Date(), window: TimeInterval) -> Bool {
        now.timeIntervalSince(updatedAt) > window
    }
}

/// Deadband helper: suppress a publish when the rendered text would not change.
public enum ReadoutDeadband {
    public static func changed(_ old: ReadoutValue?, _ new: ReadoutValue) -> Bool {
        guard let old else { return true }
        return old.text != new.text || old.unit != new.unit
    }

    public static func changedValues(_ old: [UInt8: Double], _ new: [UInt8: Double]) -> Bool {
        old != new
    }
}
