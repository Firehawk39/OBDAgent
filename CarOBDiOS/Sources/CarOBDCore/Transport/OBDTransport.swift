import Foundation

public enum OBDTransportError: Error, LocalizedError {
    case notConnected
    case timeout
    case connectionFailed(String)
    case writeFailed(String)
    case invalidEndpoint

    public var errorDescription: String? {
        switch self {
        case .notConnected:
            return "OBD adapter is not connected."
        case .timeout:
            return "Timed out waiting for adapter response."
        case .connectionFailed(let msg):
            return "Connection failed: \(msg)"
        case .writeFailed(let msg):
            return "Write failed: \(msg)"
        case .invalidEndpoint:
            return "Invalid adapter host or port."
        }
    }
}

public protocol OBDTransport: AnyObject {
    var isConnected: Bool { get }
    func connect() async throws
    func disconnect() async
    func sendAndReceive(_ command: String, timeout: TimeInterval) async throws -> String
}
