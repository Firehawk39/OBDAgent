import Foundation

/// Critically damped spring used for gauge geometry (arcs, needles, bars).
///
/// Numeric text does **not** use this — it stays static. This type is pure and
/// unit-testable; the app drives it from a display-linked frame clock.
public struct SpringChannel: Sendable, Equatable {
    public private(set) var value: Double
    public private(set) var velocity: Double
    public private(set) var target: Double
    public let stiffness: Double
    public let damping: Double

    /// - Parameters:
    ///   - stiffness: spring constant `k` (higher = snappier).
    ///   - damping: defaults to critical damping `2*sqrt(k)` (no overshoot).
    public init(value: Double = 0,
                target: Double? = nil,
                stiffness: Double = 170,
                damping: Double? = nil) {
        let k = max(1, stiffness)
        self.value = value
        self.target = target ?? value
        self.velocity = 0
        self.stiffness = k
        self.damping = damping ?? GaugeMath.criticallyDamped(stiffness: k)
    }

    public mutating func setTarget(_ newTarget: Double) {
        target = newTarget
    }

    /// Snaps immediately to the target (Reduce Motion, first paint, reset).
    public mutating func snap() {
        value = target
        velocity = 0
    }

    public mutating func snap(to newValue: Double) {
        value = newValue
        target = newValue
        velocity = 0
    }

    /// Integrates with fixed sub-steps so a long frame cannot explode.
    /// `maxSlew` clamps |velocity| in units/second.
    public mutating func advance(dt: TimeInterval, maxSlew: Double? = nil) {
        guard dt > 0 else { return }
        let maxStep = 1.0 / 240.0
        var remaining = min(dt, 0.25)
        while remaining > 0 {
            let h = min(maxStep, remaining)
            let acceleration = -stiffness * (value - target) - damping * velocity
            velocity += acceleration * h
            if let maxSlew {
                velocity = min(maxSlew, max(maxSlew * -1, velocity))
            }
            value += velocity * h
            remaining -= h
        }
        if isSettled() {
            value = target
            velocity = 0
        }
    }

    public func isSettled(epsilon: Double = 0.0005) -> Bool {
        abs(value - target) < epsilon && abs(velocity) < epsilon
    }
}

public enum GaugeMath {
    public static func criticallyDamped(stiffness: Double) -> Double {
        2 * sqrt(max(0, stiffness))
    }

    /// Clamp a value change to a maximum rate.
    public static func clampSlew(dt: TimeInterval,
                                 from: Double,
                                 to: Double,
                                 maxSlew: Double) -> Double {
        guard dt > 0, maxSlew > 0 else { return to }
        let maxDelta = maxSlew * dt
        let delta = to - from
        return from + min(maxDelta, max(maxDelta * -1, delta))
    }
}
