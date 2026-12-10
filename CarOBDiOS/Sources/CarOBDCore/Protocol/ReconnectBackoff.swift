import Foundation

/// Classification of why a fast polling cycle returned no data.
public enum LinkFailureKind: String, Sendable, Equatable {
    /// Nothing known yet.
    case none
    /// Adapter link is wedged or the adapter itself is gone (timeout, not connected, transport error).
    case transportDead
    /// Adapter answers, but no ECU responds — car unplugged, ignition off, bus silent.
    case noVehicleData
    /// Adapter answers and some ECUs answer; individual sensors are silent.
    case ecuSilent
    /// Adapter answers but PIDs fail to decode — junk on the line rather than silence.
    case garbage
    case unknown
}

/// Simple exponential backoff schedule shared by reconnect / re-link logic.
///
/// Delays: `base`, `base*2`, `base*4`, … capped at `max`. `reset()` restores
/// the first-attempt state. Pure value type so it can be unit tested.
public struct ReconnectBackoff: Sendable, Equatable {
    public let baseDelaySeconds: Double
    public let maxDelaySeconds: Double
    public private(set) var attempts: Int

    public init(baseDelaySeconds: Double = 5, maxDelaySeconds: Double = 300, attempts: Int = 0) {
        let base = max(0.1, baseDelaySeconds)
        self.baseDelaySeconds = base
        self.maxDelaySeconds = max(base, maxDelaySeconds)
        self.attempts = max(0, attempts)
    }

    /// Returns the delay to wait before this attempt and advances the counter.
    public mutating func nextDelaySeconds() -> Double {
        attempts += 1
        let raw = baseDelaySeconds * pow(2.0, Double(attempts - 1))
        return min(maxDelaySeconds, raw)
    }

    /// When the next retry would fire, `now` being the scheduling time.
    public mutating func nextAttemptDate(now: Date = Date()) -> Date {
        Date(timeIntervalSince1970: now.timeIntervalSince1970 + nextDelaySeconds())
    }

    public mutating func reset() { attempts = 0 }

    /// What `nextDelaySeconds()` would return without advancing.
    public var peekDelaySeconds: Double {
        let raw = baseDelaySeconds * pow(2.0, Double(attempts))
        return min(maxDelaySeconds, raw)
    }
}
