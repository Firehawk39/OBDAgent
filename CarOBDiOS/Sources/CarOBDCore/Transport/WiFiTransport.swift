import Foundation
#if canImport(Network)
import Network

public final class WiFiTransport: OBDTransport {
    private let host: NWEndpoint.Host
    private let port: NWEndpoint.Port
    private var connection: NWConnection?
    private let queue = DispatchQueue(label: "com.carobd.wifi")

    public private(set) var isConnected: Bool = false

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
                guard !resumed else { return }
                switch state {
                case .ready:
                    resumed = true
                    self?.isConnected = true
                    cont.resume(returning: ())
                case .failed(let err):
                    resumed = true
                    self?.isConnected = false
                    cont.resume(throwing: OBDTransportError.connectionFailed(err.localizedDescription))
                case .cancelled:
                    resumed = true
                    self?.isConnected = false
                    cont.resume(throwing: OBDTransportError.connectionFailed("Cancelled"))
                default:
                    break
                }
            }
            conn.start(queue: queue)
        }
    }

    public func disconnect() async {
        connection?.cancel()
        connection = nil
        isConnected = false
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

        var buffer = ""
        while !buffer.contains(">") {
            let chunk: String = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
                conn.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, _, err in
                    if let err = err {
                        cont.resume(throwing: OBDTransportError.connectionFailed(err.localizedDescription))
                        return
                    }
                    let str = data.flatMap { String(data: $0, encoding: .ascii) } ?? ""
                    cont.resume(returning: str)
                }
            }
            buffer.append(chunk)
        }
        return buffer
    }
}
#endif
