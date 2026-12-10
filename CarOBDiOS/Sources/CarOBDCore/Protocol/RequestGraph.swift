import Foundation

public enum RequestTier: Int, Codable, Sendable, Comparable {
    case fast = 0
    case normal = 1
    case slow = 2
    case diagnostic = 3

    public static func < (lhs: RequestTier, rhs: RequestTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public struct RequestDefinition: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var command: String
    public var header: String
    public var tier: RequestTier
    public var intervalTicks: Int
    public var timeoutSeconds: Double?
    public var retryCount: Int?
    public var ecuID: String?

    public init(id: String, command: String, header: String = "7DF", tier: RequestTier = .normal,
                intervalTicks: Int = 1, timeoutSeconds: Double? = nil,
                retryCount: Int? = nil, ecuID: String? = nil) {
        self.id = id
        self.command = command.replacingOccurrences(of: " ", with: "").uppercased()
        self.header = header.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        self.tier = tier
        self.intervalTicks = max(1, intervalTicks)
        self.timeoutSeconds = timeoutSeconds
        self.retryCount = retryCount
        self.ecuID = ecuID
    }

    public var groupingKey: String { "\(header):\(command)" }
}

public struct ScheduledRequestGroup: Sendable {
    public let header: String
    public let command: String
    public let requests: [RequestDefinition]
}

/// Deterministic, stateless planner: tick and ECU availability fully determine
/// which grouped adapter transactions are due. The caller remains responsible
/// for generation cancellation and atomically committing the resulting cycle.
public enum ProfileRequestScheduler {
    public static func dueGroups(
        from requests: [RequestDefinition],
        tick: Int,
        onlineECUs: Set<String>? = nil
    ) -> [ScheduledRequestGroup] {
        let due = requests.filter { request in
            guard tick % max(1, request.intervalTicks) == 0 else { return false }
            if let ecuID = request.ecuID, let onlineECUs = onlineECUs,
               !onlineECUs.contains(ecuID) { return false }
            return true
        }

        var order: [String] = []
        var grouped: [String: [RequestDefinition]] = [:]
        for request in due {
            let key = request.groupingKey
            if grouped[key] == nil { order.append(key) }
            grouped[key, default: []].append(request)
        }
        return order.compactMap { key in
            guard let entries = grouped[key], let first = entries.first else { return nil }
            return ScheduledRequestGroup(header: first.header, command: first.command, requests: entries)
        }
    }
}
