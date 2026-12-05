import Foundation

public struct CANResponseFrame: Sendable, Hashable {
    public let header: String
    public let payload: [UInt8]

    public init(header: String, payload: [UInt8]) {
        self.header = header
        self.payload = payload
    }
}

public enum CAN11bitHelper {
    /// Standard 11-bit CAN request-to-response header mapping (`CAN11bitHelper`).
    public static func expectedResponseHeaders(forRequestHeader requestHeader: String) -> [String] {
        let h = requestHeader.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if h.isEmpty || h == "7DF" {
            return ["7E8", "7E9", "7EA", "7EB", "7EC", "7ED", "7EE", "7EF"]
        }
        guard let reqVal = UInt32(h, radix: 16), h.count == 3 else {
            return [h]
        }
        return [String(format: "%03X", reqVal + 8)]
    }

    public static func ecuName(forHeader header: String) -> String {
        switch header.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "7E0", "7E8": return "ECM (Engine)"
        case "7E1", "7E9": return "TCM (7DCT / AT)"
        case "7E2", "7EA": return "HEV / BMS / ECU #3"
        case "7D1", "7D9": return "ABS / ESP"
        case "7C6", "7CE": return "Instrument Cluster"
        case "7A0", "7A8": return "BCM"
        case "7D5", "7DD": return "EPB"
        case "7D6", "7DE": return "TPMS"
        case "7D4", "7DC": return "MDPS (Steering)"
        case "7E4", "7EC": return "EV BMS"
        case "7E5", "7ED": return "ABS / AirBag"
        case "7DF": return "Functional (All ECUs)"
        default: return "ECU \(header.uppercased())"
        }
    }

    /// Parses UDS Negative Response (`7F <sid> <nrc>`). Returns human-readable message if negative.
    public static func negativeResponseDescription(from payload: [UInt8]) -> String? {
        guard payload.count >= 3, payload[0] == 0x7F else { return nil }
        let sid = payload[1]
        let nrc = payload[2]
        let reason: String
        switch nrc {
        case 0x10: reason = "General reject"
        case 0x11: reason = "Service not supported"
        case 0x12: reason = "Sub-function not supported"
        case 0x13: reason = "Incorrect message length"
        case 0x22: reason = "Conditions not correct"
        case 0x24: reason = "Request sequence error"
        case 0x31: reason = "Request out of range"
        case 0x33: reason = "Security access denied"
        case 0x35: reason = "Invalid key"
        case 0x36: reason = "Exceeded number of attempts"
        case 0x37: reason = "Required time delay not expired"
        case 0x72: reason = "General programming failure"
        case 0x78: reason = "Response pending"
        case 0x7E: reason = "Sub-function not supported in active session"
        case 0x7F: reason = "Service not supported in active session"
        default: reason = String(format: "NRC 0x%02X", nrc)
        }
        return String(format: "Negative response (7F %02X %02X): %@", sid, nrc, reason)
    }
}

public enum ISOTPAssembler {
    private static let noiseMarkers: Set<String> = [
        "SEARCHING...", "BUS INIT...", "STOPPED", "NO DATA", "UNABLE TO CONNECT",
        "CAN ERROR", "BUFFER FULL", "<DATA ERROR", "OK", "?"
    ]

    /// Legacy/ATH0 hex assembly (`0:`, `1:` prefixes or plain space-separated hex bytes).
    /// Also safely handles single/multi-frame `ATH1` lines when passed directly.
    public static func assembleHexLines(_ raw: String) -> [UInt8]? {
        let frames = assembleCANFrames(raw)
        if let first = frames.first, !first.payload.isEmpty {
            return first.payload
        }

        let lines = raw
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != ">" }

        var hexTokens: [String] = []
        var expectedFirstFrameLen: Int?

        for line in lines {
            let upper = line.uppercased()
            if noiseMarkers.contains(upper) { continue }

            // Multi-frame ELM line prefix e.g. "0: 49 02 01 ..." or "1: ..."
            if let colonRange = line.range(of: ":") {
                let prefix = line[..<colonRange.lowerBound].trimmingCharacters(in: .whitespaces)
                if Int(prefix, radix: 16) != nil {
                    let after = String(line[colonRange.upperBound...])
                    hexTokens.append(contentsOf: splitHexBytes(after))
                    continue
                }
            }

            let tokens = splitHexBytes(line)
            // Byte count line before multi-frame (e.g. "014" or "029")
            if tokens.isEmpty && line.count == 3, let total = Int(line, radix: 16) {
                expectedFirstFrameLen = total
                continue
            }
            hexTokens.append(contentsOf: tokens)
        }

        guard !hexTokens.isEmpty else { return nil }
        var bytes = hexTokens.compactMap { UInt8($0, radix: 16) }
        if let len = expectedFirstFrameLen, bytes.count > len {
            bytes = Array(bytes.prefix(len))
        }
        return bytes.isEmpty ? nil : bytes
    }

    /// Parses ELM327 `ATH1` (or `ATH0`) responses into grouped ISO-TP CAN payloads per response header.
    public static func assembleCANFrames(_ raw: String, requestHeader: String? = nil) -> [CANResponseFrame] {
        let lines = raw
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != ">" }

        // Group raw hex payloads by detected CAN header (e.g. "7E8", "7E9", "7CE").
        var orderedHeaders: [String] = []
        var groupedLines: [String: [String]] = [:]

        for line in lines {
            let upper = line.uppercased()
            if noiseMarkers.contains(upper) { continue }

            if let (hdr, frameHex) = extractCANHeaderAndFrameHex(from: upper) {
                if groupedLines[hdr] == nil {
                    orderedHeaders.append(hdr)
                    groupedLines[hdr] = []
                }
                groupedLines[hdr]?.append(frameHex)
            }
        }

        // If no 3-char CAN headers were present (ATH0 mode), return empty so caller uses ATH0 path cleanly.
        guard !orderedHeaders.isEmpty else { return [] }

        let allowedHeaders: Set<String>? = requestHeader.map {
            Set(CAN11bitHelper.expectedResponseHeaders(forRequestHeader: $0))
        }

        var results: [CANResponseFrame] = []
        for hdr in orderedHeaders {
            if let allowed = allowedHeaders, !allowed.contains(hdr) {
                continue
            }
            guard let frameHexList = groupedLines[hdr],
                  let payload = decodeISOTPFrames(frameHexList) else {
                continue
            }
            results.append(CANResponseFrame(header: hdr, payload: payload))
        }

        // If strict header filter matched nothing (e.g. non-standard gateway response ID), fall back to all decoded headers
        if results.isEmpty {
            for hdr in orderedHeaders {
                if let frameHexList = groupedLines[hdr],
                   let payload = decodeISOTPFrames(frameHexList) {
                    results.append(CANResponseFrame(header: hdr, payload: payload))
                }
            }
        }

        return results
    }

    /// Computes positive-response service/PID echo byte length to strip before CustomPID decoding.
    /// Verified in `DecodeCAN11bit.MoveNext` (`0902` -> 3 bytes `49 02 01`, `22xxxx` -> 3 bytes, `01xx`/`21xx` -> 2 bytes).
    public static func pidEchoByteCount(for command: String) -> Int {
        let clean = command
            .replacingOccurrences(of: " ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        if clean.hasPrefix("0902") {
            return 3 // 49 02 01 <VIN...>
        }
        if clean == "03" || clean == "07" || clean == "0A" {
            return 1
        }
        return max(1, clean.count / 2)
    }

    /// Strips the echoed service + PID bytes from a full ISO-TP response payload.
    public static func stripEcho(from payload: [UInt8], command: String) -> [UInt8] {
        let echoLen = pidEchoByteCount(for: command)
        return payload.count > echoLen ? Array(payload.dropFirst(echoLen)) : payload
    }

    private static func extractCANHeaderAndFrameHex(from line: String) -> (String, String)? {
        let parts = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if parts.count >= 2, parts[0].count == 3, parts[0].allSatisfy(\.isHexDigit) {
            let body = parts.dropFirst().joined()
            if !body.isEmpty && body.allSatisfy(\.isHexDigit) && body.count % 2 == 0 {
                return (parts[0], body)
            }
        }
        // Compact ATS0 + ATH1 line: odd total length = 3 hex header chars + even frame hex chars.
        let compact = parts.joined()
        if parts.count == 1,
           compact.count >= 7,
           compact.count % 2 == 1,
           compact.allSatisfy(\.isHexDigit) {
            let hdr = String(compact.prefix(3))
            let body = String(compact.dropFirst(3))
            if hdr.hasPrefix("7") || hdr.hasPrefix("6") {
                return (hdr, body)
            }
        }
        return nil
    }

    private static func decodeISOTPFrames(_ framesHex: [String]) -> [UInt8]? {
        var collected: [UInt8] = []
        var expectedLen: Int?
        var expectedSeq: UInt8 = 1
        var inMultiFrame = false

        for hex in framesHex {
            let bytes = hexStringToBytes(hex)
            guard !bytes.isEmpty else { continue }
            let pci = bytes[0]
            let frameType = pci & 0xF0

            switch frameType {
            case 0x00:
                // Single Frame: low nibble = payload byte count (1..7)
                let sfLen = Int(pci & 0x0F)
                let data = Array(bytes.dropFirst(1))
                if sfLen > 0 {
                    // Ignore UDS 0x7F <sid> 0x78 (Response Pending) intermediate frames
                    if sfLen >= 3 && data.count >= 3 && data[0] == 0x7F && data[2] == 0x78 {
                        continue
                    }
                    return Array(data.prefix(sfLen))
                }
                return data

            case 0x10:
                // First Frame: 12-bit length = ((pci & 0x0F) << 8) | bytes[1]
                guard bytes.count >= 2 else { continue }
                expectedLen = (Int(pci & 0x0F) << 8) | Int(bytes[1])
                collected = Array(bytes.dropFirst(2))
                expectedSeq = 1
                inMultiFrame = true

            case 0x20:
                // Consecutive Frame: sequence index 0..F (wraps 0x2F -> 0x20)
                guard inMultiFrame else { continue }
                let seq = pci & 0x0F
                guard seq == expectedSeq else { continue }
                collected.append(contentsOf: bytes.dropFirst(1))
                expectedSeq = (expectedSeq + 1) & 0x0F

            case 0x30:
                // Flow Control frame echoed — ignore
                continue

            default:
                // Raw payload without PCI
                collected.append(contentsOf: bytes)
            }
        }

        if let len = expectedLen, len > 0, collected.count >= len {
            return Array(collected.prefix(len))
        }
        return collected.isEmpty ? nil : collected
    }

    private static func hexStringToBytes(_ hex: String) -> [UInt8] {
        let chars = Array(hex)
        var out: [UInt8] = []
        out.reserveCapacity(chars.count / 2)
        var i = 0
        while i + 1 < chars.count {
            if let b = UInt8(String([chars[i], chars[i + 1]]), radix: 16) {
                out.append(b)
            }
            i += 2
        }
        return out
    }

    private static func splitHexBytes(_ s: String) -> [String] {
        let stripped = s.replacingOccurrences(of: " ", with: "").uppercased()
        guard !stripped.isEmpty, stripped.allSatisfy({ $0.isHexDigit }), stripped.count % 2 == 0 else {
            // Fall back to space-separated tokens
            return s
                .split(separator: " ")
                .map { String($0).uppercased() }
                .filter { $0.count == 2 && $0.allSatisfy(\.isHexDigit) }
        }
        var out: [String] = []
        var idx = stripped.startIndex
        while idx < stripped.endIndex {
            let next = stripped.index(idx, offsetBy: 2)
            out.append(String(stripped[idx..<next]))
            idx = next
        }
        return out
    }
}
