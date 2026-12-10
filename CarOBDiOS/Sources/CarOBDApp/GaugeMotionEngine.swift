import Foundation
import CarOBDCore

/// Display-linked motion driver for gauge geometry.
///
/// This is a plain reference type (not `ObservableObject`): `TimelineView`
/// re-renders its `Canvas` every frame, and `advance(to:)` mutates the spring
/// in place without triggering SwiftUI invalidation. Numeric text never uses
/// this — only arcs, needles, and bars animate.
final class GaugeMotionEngine {
    private var spring: SpringChannel
    private var lastFrame: Date?

    init(value: Double = 0, stiffness: Double = 170) {
        self.spring = SpringChannel(value: value, target: value, stiffness: stiffness)
    }

    var progress: Double { spring.value }
    var targetProgress: Double { spring.target }

    func setTarget(_ newTarget: Double) {
        spring.setTarget(min(1, max(0, newTarget)))
    }

    func snap(to value: Double) {
        spring.snap(to: min(1, max(0, value)))
        lastFrame = nil
    }

    func snapToTarget() {
        spring.snap()
    }

    /// Advances by the real elapsed time. Used by `TimelineView(.animation)`.
    func advance(to date: Date) {
        defer { lastFrame = date }
        guard let lastFrame else { return }
        let dt = date.timeIntervalSince(lastFrame)
        // Ignore the first-frame gap and any pathological pause.
        guard dt > 0, dt < 0.25 else { return }
        spring.advance(dt: dt)
    }
}
