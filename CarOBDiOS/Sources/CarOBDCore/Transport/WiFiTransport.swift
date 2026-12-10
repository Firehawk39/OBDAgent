import Foundation
#if canImport(Network)
import Network

/// Claims a checked continuation resumption exactly once.
private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var resumed = false
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if resumed { return false }
        resumed = true
        return true
    }
}

public final class WiFiTransport: OBDTransport {
    private let host: NWEndpoint.Host
    private let port: NWEndpoint.Port
    private var connection: NWConnection?
    private let queue = DispatchQueue(label: "com.carobd.wifi")
    /// Safety valve: never let a junk stream grow the response buffer forever.
    private let maxReceiveBufferChars = 8192

    public private(set) var isConnected: Bool = false

    /// Fired when an established connection drops unexpectedly. Not fired on
    /// a clean `disconnect()`.
    public var onUnexpectedDisconnect: (@Sendable () -> Void)?

    public init(host: String = "192.168.0.10", port: UInt16 = 35000) throws {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw OBDTransportError.invalidEndpoint
        }
        self.host = NWEndpoint.Host(host)
        self.port = nwPort
    }

    public func connect() async throws {
        let conn = NWConnection(host: host, port: port, using: .tcp)
        self.connection = conn

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            var resumed = false
            conn.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    if !resumed {
                        resumed = true
                        self?.isConnected = true
                        cont.resume(returning: ())
                    }
                case .failed(let err):
                    let wasConnected = self?.isConnected ?? false
                    self?.isConnected = false
                    if !resumed {
                        resumed = true
                        cont.resume(throwing: OBDTransportError.connectionFailed(err.localizedDescription))
                    } else if wasConnected {
                        self?.onUnexpectedDisconnect?()
                    }
                case .cancelled:
                    let wasConnected = self?.isConnected ?? false
                    self?.isConnected = false
                    if !resumed {
                        resumed = true
                        cont.resume(throwing: OBDTransportError.connectionFailed("Cancelled"))
                    } else if wasConnected {
                        self?.onUnexpectedDisconnect?()
                    }
                default:
                    break
                }
            }
            conn.start(queue: queue)
        }
    }

    public func disconnect() async {
        let conn = connection
        isConnected = false   // mark clean disconnect before cancelling
        conn?.cancel()
        connection = nil
    }

    public func sendAndReceive(_ command: String, timeout: TimeInterval = 5.0) async throws -> String {
        guard isConnected, let conn = connection else {
            throw OBDTransportError.notConnected
        }
        let payload = (command.trimmingCharacters(in: .whitespacesAndNewlines) + "\r")
        guard let data = payload.data(using: .ascii) else {
            throw OBDTransportError.writeFailed("ASCII encoding failed")
        }

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            conn.send(content: data, completion: .contentProcessed { err in
                if let err = err {
                    cont.resume(throwing: OBDTransportError.writeFailed(err.localizedDescription))
                } else {
                    cont.resume(returning: ())
                }
            })
        }

        let deadline = Date().addingTimeInterval(max(0.1, timeout))
        var buffer = ""
        while !buffer.contains(">") {
            if buffer.count > maxReceiveBufferChars {
                conn.cancel(); isConnected = false
                throw OBDTransportError.connectionFailed("Response buffer overflow; resyncing")
            }
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else {
                conn.cancel(); isConnected = false
                onUnexpectedDisconnect?()
                throw OBDTransportError.timeout
            }
            let chunk: String
            do {
                chunk = try await receiveWithTimeout(conn: conn, timeout: remaining)
            } catch {
                conn.cancel(); isConnected = false
                onUnexpectedDisconnect?()
                throw error
            }
            buffer.append(chunk)
        }
        return buffer
    }

    // MARK: - Timeout-protected receive

    private func receiveWithTimeout(conn: NWConnection, timeout: TimeInterval) async throws -> String {
        let sleepNs = UInt64(max(0.001, timeout) * 1_000_000_000)
        return try await withThrowingTaskGroup(of: String.self) { group in
            defer { group.cancelAll() }
            group.addTask { try await receiveOneChunk(conn: conn) }
            group.addTask {
                try await Task.sleep(nanoseconds: sleepNs)
                throw OBDTransportError.timeout
            }
            guard let result = try await group.next() else { throw OBDTransportError.timeout }
            return result
        }
    }

    private func receiveOneChunk(conn: NWConnection) async throws -> String {
        let once = ResumeOnce()
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
            conn.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, _, err in
                guard once.claim() else { return }
                if let err = err {
                    cont.resume(throwing: OBDTransportError.connectionFailed(err.localizedDescription))
                    return
                }
                // Lossy chunk handling: drop stray non-ASCII bytes rather than
                // discarding the whole notification.
                let raw = data ?? Data()
                let ascii = raw.filter { $0 < 0x80 }
                let str = String(decoding: ascii, as: UTF8.self)
                cont.resume(returning: str)
            }
        }
    }
}
#endif
