import Foundation

public struct SessionTraceEntry: Codable, Sendable {
    public let timestamp: Date
    public let profileID: String
    public let transport: String
    public let header: String
    public let command: String
    public let response: String
    public let decoder: String?
    public let value: Double?
    public let freshness: SensorFreshness?

    public init(timestamp: Date = Date(), profileID: String, transport: String, header: String,
                command: String, response: String, decoder: String? = nil,
                value: Double? = nil, freshness: SensorFreshness? = nil) {
        self.timestamp = timestamp
        self.profileID = profileID
        self.transport = transport
        self.header = header
        self.command = command
        self.response = response
        self.decoder = decoder
        self.value = value
        self.freshness = freshness
    }
}

public final class SessionTraceRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private let capacity: Int
    private var storage: [SessionTraceEntry] = []

    public init(capacity: Int = 5_000) { self.capacity = max(100, capacity) }

    public func append(_ entry: SessionTraceEntry) {
        lock.lock()
        storage.append(entry)
        if storage.count > capacity { storage.removeFirst(storage.count - capacity) }
        lock.unlock()
    }

    public func annotateLatest(profileID: String, header: String, command: String,
                               decoder: String, value: Double?) {
        lock.lock()
        defer { lock.unlock() }
        guard let index = storage.lastIndex(where: {
            $0.profileID == profileID && $0.header == header &&
            $0.command.filter { !$0.isWhitespace }.uppercased() == command.filter { !$0.isWhitespace }.uppercased()
        }) else { return }
        let old = storage[index]
        storage.append(SessionTraceEntry(
            timestamp: Date(), profileID: old.profileID, transport: old.transport,
            header: old.header, command: old.command, response: old.response,
            decoder: decoder, value: value, freshness: .fresh
        ))
        if storage.count > capacity { storage.removeFirst(storage.count - capacity) }
    }

    public func recent(limit: Int = 500) -> [SessionTraceEntry] {
        lock.lock()
        defer { lock.unlock() }
        return Array(storage.suffix(max(1, min(limit, capacity))))
    }

    public func exportJSON(limit: Int = 5_000) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(recent(limit: limit))
    }
}

public enum ReplayTransportError: Error, LocalizedError {
    case notConnected
    case exhausted
    case invalidTrace
    case commandMismatch(expected: String, received: String)

    public var errorDescription: String? {
        switch self {
        case .notConnected: return "Replay transport is not connected."
        case .exhausted: return "Replay trace has no more adapter responses."
        case .invalidTrace: return "Replay trace JSON is invalid."
        case .commandMismatch(let expected, let received):
            return "Replay expected \(expected) but received \(received)."
        }
    }
}

/// Deterministic adapter replay for captured command/response traces.
public final class SessionTraceReplayTransport: OBDTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let entries: [SessionTraceEntry]
    private var cursor = 0
    private var connected = false

    public init(entries: [SessionTraceEntry]) {
        self.entries = entries.filter { !$0.command.isEmpty && $0.decoder == nil }
    }

    public convenience init(traceData: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let entries = try? decoder.decode([SessionTraceEntry].self, from: traceData) else {
            throw ReplayTransportError.invalidTrace
        }
        self.init(entries: entries)
    }

    public var isConnected: Bool {
        lock.lock()
        defer { lock.unlock() }
        return connected
    }

    public func connect() async throws {
        setConnected(true)
    }

    public func disconnect() async {
        setConnected(false)
    }

    public func sendAndReceive(_ command: String, timeout: TimeInterval) async throws -> String {
        try nextResponse(for: command)
    }

    private func setConnected(_ value: Bool) {
        lock.lock()
        connected = value
        lock.unlock()
    }

    private func nextResponse(for command: String) throws -> String {
        lock.lock()
        defer { lock.unlock() }
        guard connected else { throw ReplayTransportError.notConnected }
        guard cursor < entries.count else { throw ReplayTransportError.exhausted }
        let expected = entries[cursor].command
        guard Self.normalize(expected) == Self.normalize(command) else {
            throw ReplayTransportError.commandMismatch(expected: expected, received: command)
        }
        cursor += 1
        return entries[cursor - 1].response
    }

    private static func normalize(_ command: String) -> String {
        command.filter { !$0.isWhitespace }.uppercased()
    }
}
