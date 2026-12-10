import Foundation

/// A deterministic, presentation-ready view of the connect sequence.
///
/// The view model owns the transitions; this type only maps the current stage
/// to a checklist step, a title, and a progress fraction so the UI never
/// invents its own ordering. Pure and unit-testable.
public enum ConnectionStep: Int, CaseIterable, Sendable {
    case link
    case elmInit
    case pids
    case ecus
    case live

    public var title: String {
        switch self {
        case .link: return "Bluetooth / Wi-Fi"
        case .elmInit: return "Adapter init"
        case .pids: return "Supported PIDs"
        case .ecus: return "ECU discovery"
        case .live: return "Live data"
        }
    }
}

public enum ConnectionStepState: Equatable, Sendable {
    case done
    case current
    case pending
    case failed
}

public enum ConnectionStage: Equatable, Sendable {
    case idle
    case bluetoothScan
    case bluetoothConnecting
    case elmInit
    case pidCacheHit
    case pidScan(progress: Double)
    case ecuProbe
    case vinFetch
    case live
    case relinking(attempt: Int)
    case failed(stage: String, step: Int, message: String)

    public var isInProgress: Bool {
        switch self {
        case .idle, .live, .failed: return false
        case .bluetoothScan, .bluetoothConnecting, .elmInit, .pidCacheHit,
             .pidScan, .ecuProbe, .vinFetch, .relinking:
            return true
        }
    }

    public var isRelinking: Bool {
        if case .relinking = self { return true }
        return false
    }

    public var isFailure: Bool {
        if case .failed = self { return true }
        return false
    }

    /// Coarse step used by the checklist. `live` is the last step.
    public var activeStep: Int {
        switch self {
        case .idle, .bluetoothScan, .bluetoothConnecting, .relinking:
            return ConnectionStep.link.rawValue
        case .failed(_, let step, _):
            return step
        case .elmInit:
            return ConnectionStep.elmInit.rawValue
        case .pidCacheHit, .pidScan:
            return ConnectionStep.pids.rawValue
        case .ecuProbe, .vinFetch:
            return ConnectionStep.ecus.rawValue
        case .live:
            return ConnectionStep.live.rawValue
        }
    }

    /// Deterministic 0…1 progress. Never animated as a number.
    public var progress: Double {
        switch self {
        case .idle:
            return 0
        case .bluetoothScan:
            return 0.04
        case .bluetoothConnecting:
            return 0.12
        case .elmInit:
            return 0.24
        case .pidCacheHit:
            return 0.48
        case .pidScan(let progress):
            let clamped = min(1, max(0, progress))
            return 0.36 + 0.24 * clamped
        case .ecuProbe:
            return 0.70
        case .vinFetch:
            return 0.86
        case .live:
            return 1
        case .relinking:
            return 0
        case .failed:
            return 0
        }
    }

    public var title: String {
        switch self {
        case .idle: return "Not connected"
        case .bluetoothScan: return "Scanning for adapters…"
        case .bluetoothConnecting: return "Opening adapter link…"
        case .elmInit: return "Starting ELM327…"
        case .pidCacheHit: return "Using cached PIDs…"
        case .pidScan: return "Scanning supported PIDs…"
        case .ecuProbe: return "Discovering ECUs…"
        case .vinFetch: return "Reading VIN…"
        case .live: return "Live"
        case .relinking(let attempt): return "Re-linking… (attempt \(max(1, attempt)))"
        case .failed(let stage, _, _): return "Failed during \(stage)"
        }
    }

    public var detail: String {
        switch self {
        case .failed(_, _, let message): return message
        case .relinking: return "Values hold their last reading until the link returns."
        case .live: return ""
        default: return ""
        }
    }

    public var stepName: String {
        switch self {
        case .idle: return "idle"
        case .bluetoothScan: return "Bluetooth scan"
        case .bluetoothConnecting: return "Bluetooth connect"
        case .elmInit: return "ELM init"
        case .pidCacheHit: return "PID cache"
        case .pidScan: return "PID scan"
        case .ecuProbe: return "ECU probe"
        case .vinFetch: return "VIN fetch"
        case .live: return "live"
        case .relinking: return "re-link"
        case .failed(let stage, _, _): return stage
        }
    }

    public func state(for step: ConnectionStep) -> ConnectionStepState {
        if case .failed = self, step.rawValue == activeStep {
            return .failed
        }
        if case .live = self { return .done }
        if step.rawValue < activeStep { return .done }
        if step.rawValue == activeStep {
            return isInProgress ? .current : .done
        }
        return .pending
    }
}
