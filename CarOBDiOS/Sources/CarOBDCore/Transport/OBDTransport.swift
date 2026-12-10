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

/// Capability for transports that can stream raw incoming text — required for
/// ELM327 monitor modes (`ATMA`/`ATMR`/`ATMT`), which never emit `>` prompts.
public protocol OBDStreamTransport: OBDTransport {
    /// Receives each completed line of streamed text (called on a transport queue).
    var streamLineHandler: (@Sendable (String) -> Void)? { get set }
    /// Routes incoming text to `streamLineHandler` line-by-line instead of
    /// accumulating for `>`-terminated command responses.
    func setStreamingMode(_ enabled: Bool) async
    /// Writes one raw byte — any RS232 character aborts ELM327 monitor mode.
    func writeRawByte(_ byte: UInt8) async
}
