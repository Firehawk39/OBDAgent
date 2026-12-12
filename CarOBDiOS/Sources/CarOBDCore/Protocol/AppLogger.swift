import Foundation
#if canImport(OSLog)
import OSLog
#endif

public enum LogLevel: String, Sendable, CaseIterable {
    case debug = "DEBUG"
    case info  = "INFO"
    case warn  = "WARN"
    case error = "ERROR"
}

public enum LogCategory: String, Sendable {
    case app    = "APP"
    case ui     = "UI"
    case net    = "NET"
    case obd    = "OBD"
    case scan   = "SCAN"
    case poll   = "POLL"
    case diag   = "DIAG"
    case mcp    = "MCP"
    case trip   = "TRIP"
    case rec    = "REC"
    case care   = "CARE"
    case safety = "SAFETY"
}

/// Thread-safe, zero-dependency enterprise ring-buffer logger shared across CarOBDCore and CarOBDApp.
/// Captures timestamped, categorized events for live inspection over MCP (`carobd_get_logs`).
public final class AppLogger: @unchecked Sendable {
    public static let shared = AppLogger(capacity: 1500)

    private let lock = NSLock()
    private let capacity: Int
    private var entries: [String] = []
    private var totalLogged: Int = 0
    private var droppedCount: Int = 0
    private var errorCount: Int = 0
    private var warnCount: Int = 0

    private static let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    #if canImport(OSLog)
    private let osLogger = os.Logger(subsystem: "com.carobd.app", category: "CarOBD")
    #endif

    public init(capacity: Int = 1500) {
        self.capacity = max(100, capacity)
        self.entries.reserveCapacity(self.capacity)
    }

    public func log(
        _ level: LogLevel = .info,
        _ category: LogCategory,
        _ message: String
    ) {
        let now = Date()
        let sanitized = message
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\n", with: " ")

        lock.lock()
        let ts = Self.formatter.string(from: now)
        let line = "[\(ts)] [\(level.rawValue)] [\(category.rawValue)] \(sanitized)"
        entries.append(line)
        totalLogged += 1
        if level == .error { errorCount += 1 }
        if level == .warn { warnCount += 1 }
        if entries.count > capacity {
            let overflow = entries.count - capacity
            entries.removeFirst(overflow)
            droppedCount += overflow
        }
        lock.unlock()

        #if canImport(OSLog)
        switch level {
        case .debug: osLogger.debug("\(line, privacy: .public)")
        case .info:  osLogger.info("\(line, privacy: .public)")
        case .warn:  osLogger.warning("\(line, privacy: .public)")
        case .error: osLogger.error("\(line, privacy: .public)")
        }
        #endif
    }

    public func debug(_ category: LogCategory, _ message: String) { log(.debug, category, message) }
    public func info(_ category: LogCategory, _ message: String) { log(.info, category, message) }
    public func warn(_ category: LogCategory, _ message: String) { log(.warn, category, message) }
    public func error(_ category: LogCategory, _ message: String) { log(.error, category, message) }

    public func recent(limit: Int = 100) -> [String] {
        let clamped = max(1, min(limit, capacity))
        lock.lock()
        defer { lock.unlock() }
        return Array(entries.suffix(clamped))
    }

    public func stats() -> [String: Any] {
        lock.lock()
        defer { lock.unlock() }
        return [
            "buffered": entries.count,
            "capacity": capacity,
            "total_logged": totalLogged,
            "dropped": droppedCount,
            "warn_count": warnCount,
            "error_count": errorCount
        ]
    }
}
