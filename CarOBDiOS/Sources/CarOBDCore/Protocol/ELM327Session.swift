import Foundation

public enum ELM327Error: Error, LocalizedError {
    case invalidHexResponse(String)
    case noData(String)
    case unexpectedResponse(String)
    case negativeResponse(String)

    public var errorDescription: String? {
        switch self {
        case .invalidHexResponse(let r): return "Invalid hex response: \(r)"
        case .noData(let cmd): return "NO DATA for \(cmd)"
        case .unexpectedResponse(let r): return "Unexpected response: \(r)"
        case .negativeResponse(let msg): return msg
        }
    }
}

public struct ECUDTCResult: Identifiable, Sendable, Hashable {
    public let header: String
    public let ecuName: String
    public let dtcs: [DiagnosticTroubleCode]

    public var id: String { header }

    public init(header: String, ecuName: String, dtcs: [DiagnosticTroubleCode]) {
        self.header = header
        self.ecuName = ecuName
        self.dtcs = dtcs
    }
}

public struct Mode06Result: Identifiable, Sendable, Hashable {
    public let mid: UInt8
    public let tid: UInt8
    public let rawValue: Double
    public let minLimit: Double
    public let maxLimit: Double
    public let passed: Bool

    public var id: String { String(format: "%02X-%02X", mid, tid) }
    public var label: String { String(format: "MID $%02X TID $%02X", mid, tid) }
}

public struct ReadinessMonitorStatus: Identifiable, Sendable, Hashable {
    public let id: String
    public let name: String
    public let supported: Bool
    public let ready: Bool
}

public struct EmissionReadinessReport: Sendable, Hashable {
    public let milOn: Bool
    public let dtcCount: Int
    public let isCompressionIgnition: Bool
    public let monitors: [ReadinessMonitorStatus]
}

public struct VehicleInfoMode09: Sendable, Hashable {
    public let vin: String
    public let calibrationIDs: [String]
    public let ecuNames: [String]
}

public struct ECUProbeResult: Identifiable, Sendable, Hashable {
    public let header: String
    public let ecuName: String
    public let responded: Bool
    public let summary: String

    public var id: String { header }
}

public actor ELM327Session {
    private let transport: OBDTransport
    private var currentHeader: String = "7DF"
    private var currentFlowControlHeader: String = ""

    public init(transport: OBDTransport) {
        self.transport = transport
    }

    public func connect() async throws {
        try await transport.connect()
    }

    public func disconnect() async {
        await transport.disconnect()
        currentHeader = "7DF"
        currentFlowControlHeader = ""
        AppLogger.shared.info(.obd, "Session disconnected")
    }

    /// Initializes the ELM327 / STN adapter with Chinese clone resilience (`ATAL`, `ATCAF1`, `ATSP6` -> `ATSP0` fallback).
    @discardableResult
    public func initialize() async throws -> String {
        try await connect()
        let z = try await sendRaw("ATZ", timeout: 3.0)
        for cmd in ["ATE0", "ATL0", "ATS0", "ATH1", "ATAL", "ATCAF1", "ATAT1"] {
            _ = try? await sendRaw(cmd, timeout: 2.0)
        }
        // Hyundai i20 BC3 uses ISO 15765-4 CAN 11-bit 500 kbps (ATSP6). Fall back to ATSP0 if unsupported.
        let sp6 = (try? await sendRaw("ATSP6", timeout: 2.0)) ?? ""
        if sp6.uppercased().contains("?") || sp6.uppercased().contains("ERROR") {
            _ = try? await sendRaw("ATSP0", timeout: 2.0)
            AppLogger.shared.warn(.obd, "ATSP6 rejected (\(sp6)); fell back to ATSP0")
        }
        currentHeader = "7DF"
        currentFlowControlHeader = ""
        AppLogger.shared.info(.obd, "ELM initialized: \(z)")
        return z
    }

    public func sendRaw(_ command: String, timeout: TimeInterval = 2.0) async throws -> String {
        try OBDSafetyGuard.validateRawCommand(
            command,
            context: OBDSafetyContext(safeReadOnlyMode: false, vehicleSpeedKmh: 0, batteryVoltage: nil)
        )
        return try await transport.sendAndReceive(command, timeout: timeout)
    }

    /// Configures transmit CAN header + ISO-TP manual flow control (`ATFCSH`/`ATFCSD300000`/`ATFCSM1`)
    /// matching ISO-TP 11-bit CAN flow-control header mapping.
    public func setTargetECU(header: String, receiveFilter: String? = nil) async throws {
        let targetHeader = header.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let normalized = targetHeader.isEmpty ? "7DF" : targetHeader

        if normalized != currentHeader {
            _ = try await sendRaw("ATSH\(normalized)", timeout: 2.0)
            currentHeader = normalized
        }

        if normalized == "7DF" {
            if !currentFlowControlHeader.isEmpty {
                _ = try? await sendRaw("ATFCSM0", timeout: 1.5)
                _ = try? await sendRaw("ATAR", timeout: 1.5)
                currentFlowControlHeader = ""
            }
        } else {
            if currentFlowControlHeader != normalized {
                _ = try? await sendRaw("ATFCSH\(normalized)", timeout: 1.5)
                _ = try? await sendRaw("ATFCSD300000", timeout: 1.5)
                _ = try? await sendRaw("ATFCSM1", timeout: 1.5)
                if let rx = receiveFilter, !rx.isEmpty {
                    _ = try? await sendRaw("ATCRA\(rx.uppercased())", timeout: 1.5)
                }
                currentFlowControlHeader = normalized
            }
        }
    }

    /// Queries a standard OBD-II or AT-backed hex command, returning full response bytes INCLUDING positive-response SID/PID.
    public func queryHexBytes(_ command: String, expectedHeaderByte: UInt8? = nil, header: String = "7DF") async throws -> [UInt8] {
        try await setTargetECU(header: header)
        let resp = try await sendRaw(command, timeout: 3.0)
        if resp.uppercased().contains("NO DATA") {
            throw ELM327Error.noData(command)
        }

        // Prefer ATH1 CAN 11-bit frame assembly when headers are present
        let canFrames = ISOTPAssembler.assembleCANFrames(resp, requestHeader: header)
        if let matching = canFrames.first(where: { frame in
            guard let expected = expectedHeaderByte else { return true }
            return frame.payload.first == expected
        }) ?? canFrames.first {
            if let neg = CAN11bitHelper.negativeResponseDescription(from: matching.payload) {
                throw ELM327Error.negativeResponse(neg)
            }
            if let expected = expectedHeaderByte, matching.payload.first != expected {
                throw ELM327Error.unexpectedResponse(resp)
            }
            return matching.payload
        }

        // ATH0 fallback
        guard let bytes = ISOTPAssembler.assembleHexLines(resp) else {
            throw ELM327Error.invalidHexResponse(resp)
        }
        if let neg = CAN11bitHelper.negativeResponseDescription(from: bytes) {
            throw ELM327Error.negativeResponse(neg)
        }
        if let expected = expectedHeaderByte, bytes.first != expected {
            throw ELM327Error.unexpectedResponse(resp)
        }
        return bytes
    }

    /// Sends a command and returns the response payload with echoed service/PID bytes ALREADY stripped.
    public func queryStrippedPayload(command: String, header: String = "7DF", expectedPositiveSID: UInt8? = nil) async throws -> [UInt8] {
        let full = try await queryHexBytes(command, expectedHeaderByte: expectedPositiveSID, header: header)
        return ISOTPAssembler.stripEcho(from: full, command: command)
    }

    public func queryCustomPID(_ pid: CustomPIDDefinition) async throws -> Double? {
        let payload = try await queryStrippedPayload(command: pid.command, header: pid.effectiveHeader)
        return pid.decode(payload)
    }

    /// Polls a list of CustomPIDDefinitions efficiently by grouping identical `(Header, Command)` requests
    /// (groups PIDs by header and command to minimize bus requests).
    public func queryCustomPIDs(_ pids: [CustomPIDDefinition]) async -> [String: Double] {
        var results: [String: Double] = [:]
        var order: [String] = []
        var buckets: [String: (header: String, command: String, pids: [CustomPIDDefinition])] = [:]

        for pid in pids {
            let hdr = pid.effectiveHeader
            let cmd = pid.command.replacingOccurrences(of: " ", with: "").uppercased()
            let key = "\(hdr):\(cmd)"
            if buckets[key] == nil {
                order.append(key)
                buckets[key] = (hdr, cmd, [pid])
            } else {
                buckets[key]?.pids.append(pid)
            }
        }

        for key in order {
            if Task.isCancelled { break }
            guard let group = buckets[key] else { continue }
            guard let payload = try? await queryStrippedPayload(command: group.command, header: group.header) else {
                continue
            }
            for pid in group.pids {
                if let value = pid.decode(payload) {
                    results[pid.id] = value
                }
            }
        }

        return results
    }

    /// Reads Mode 02 Freeze Frame values for all standard PIDs (frame 00).
    public func readFreezeFrameValues() async -> [(pid: OBDPIDDefinition, value: Double)] {
        var readings: [(OBDPIDDefinition, Double)] = []
        for pid in PIDRegistry.standardPIDs {
            let pidHex = String(format: "%02X", pid.id)
            let cmd = "02\(pidHex)00"
            if let payload = try? await queryStrippedPayload(command: cmd, header: "7DF", expectedPositiveSID: 0x42),
               let val = pid.decode(payload) {
                readings.append((pid, val))
            }
        }
        return readings
    }

    /// Reads OBD-II Mode 06 On-Board Monitoring test results (`0601`..`0602` or `0600`).
    public func readMode06Tests() async -> [Mode06Result] {
        var out: [Mode06Result] = []
        for cmd in ["0601", "0602", "0621", "0631", "0641"] {
            guard let bytes = try? await queryHexBytes(cmd, expectedHeaderByte: 0x46, header: "7DF") else {
                continue
            }
            // Strip 0x46, then CAN ISO-15765 Mode 06 records are 9 bytes each:
            // [MID, TID, UaSid, valHi, valLo, minHi, minLo, maxHi, maxLo]
            let body = Array(bytes.dropFirst(1))
            var idx = 0
            while idx + 8 < body.count {
                let mid = body[idx]
                let tid = body[idx + 1]
                let val = Double((UInt16(body[idx + 3]) << 8) | UInt16(body[idx + 4]))
                let minV = Double((UInt16(body[idx + 5]) << 8) | UInt16(body[idx + 6]))
                let maxV = Double((UInt16(body[idx + 7]) << 8) | UInt16(body[idx + 8]))
                out.append(Mode06Result(
                    mid: mid,
                    tid: tid,
                    rawValue: val,
                    minLimit: minV,
                    maxLimit: maxV,
                    passed: val >= minV && val <= maxV
                ))
                idx += 9
            }
        }
        return out
    }

    /// Scans both generic OBD-II (`7DF` Mode `03`) and Hyundai/Kia UDS ECUs (`7E0`, `7E1`, `7D1`, `7C6`, `7A0`) via `190209`.
    public func readMultiECUDTCs(headers: [String] = ["7E0", "7E1", "7D1", "7C6", "7A0"]) async -> [ECUDTCResult] {
        var ecuResults: [ECUDTCResult] = []

        if let mode03 = try? await queryHexBytes("03", expectedHeaderByte: 0x43, header: "7DF") {
            let dtcs = DTCDecoder.decode(bytes: Array(mode03.dropFirst(2)))
            if !dtcs.isEmpty {
                ecuResults.append(ECUDTCResult(header: "7DF", ecuName: "OBD-II Standard (Mode 03)", dtcs: dtcs))
            }
        }

        for hdr in headers {
            guard let bytes = try? await queryHexBytes("190209", expectedHeaderByte: 0x59, header: hdr) else {
                continue
            }
            let dtcs = DTCDecoder.decodeUDS1902(bytes: bytes)
            ecuResults.append(ECUDTCResult(header: hdr, ecuName: CAN11bitHelper.ecuName(forHeader: hdr), dtcs: dtcs))
        }

        try? await setTargetECU(header: "7DF")
        return ecuResults
    }

    public func clearAllECUDTCs(headers: [String] = ["7E0", "7E1", "7D1", "7C6", "7A0"]) async {
        _ = try? await queryHexBytes("04", header: "7DF")
        for hdr in headers {
            _ = try? await setTargetECU(header: hdr)
            _ = try? await sendRaw("14FFFFFF", timeout: 2.0)
        }
        try? await setTargetECU(header: "7DF")
    }

    /// Reads Mode 01 PID 01 (Monitor status since DTCs cleared) per SAE J1979.
    public func readReadinessMonitors() async -> EmissionReadinessReport? {
        guard let bytes = try? await queryHexBytes("0101", expectedHeaderByte: 0x41, header: "7DF"),
              bytes.count >= 6 else {
            return nil
        }
        let a = bytes[2]
        let b = bytes[3]
        let c = bytes[4]
        let d = bytes[5]

        let milOn = (a & 0x80) != 0
        let dtcCount = Int(a & 0x7F)
        let isDiesel = (b & 0x08) != 0

        var monitors: [ReadinessMonitorStatus] = [
            ReadinessMonitorStatus(id: "misfire", name: "Misfire", supported: (b & 0x01) != 0, ready: (b & 0x10) == 0),
            ReadinessMonitorStatus(id: "fuel", name: "Fuel System", supported: (b & 0x02) != 0, ready: (b & 0x20) == 0),
            ReadinessMonitorStatus(id: "components", name: "Comprehensive Components", supported: (b & 0x04) != 0, ready: (b & 0x40) == 0),
        ]

        let sparkMonitors: [(Int, String)] = [
            (0, "Catalyst"),
            (1, "Heated Catalyst"),
            (2, "Evaporative System"),
            (3, "Secondary Air System"),
            (4, "A/C Refrigerant"),
            (5, "O2 Sensor"),
            (6, "O2 Sensor Heater"),
            (7, "EGR / VVT System"),
        ]
        let dieselMonitors: [(Int, String)] = [
            (0, "NMHC Catalyst"),
            (1, "NOx / SCR Monitor"),
            (3, "Boost Pressure"),
            (5, "Exhaust Gas Sensor"),
            (6, "PM Filter Monitoring"),
            (7, "EGR / VVT System"),
        ]
        let list = isDiesel ? dieselMonitors : sparkMonitors
        for (bit, label) in list {
            let mask = UInt8(1 << bit)
            monitors.append(ReadinessMonitorStatus(
                id: "mon_\(bit)",
                name: label,
                supported: (c & mask) != 0,
                ready: (d & mask) == 0
            ))
        }

        return EmissionReadinessReport(
            milOn: milOn,
            dtcCount: dtcCount,
            isCompressionIgnition: isDiesel,
            monitors: monitors
        )
    }

    /// Reads Mode 09 Vehicle Information (`0902` VIN, `0904` Calibration IDs, `090A` ECU Names).
    public func readMode09VehicleInfo() async -> VehicleInfoMode09 {
        let vin = await parseMode09Strings(cmd: "0902", pidByte: 0x02).first ?? "Unavailable"
        let calIDs = await parseMode09Strings(cmd: "0904", pidByte: 0x04)
        let ecuNames = await parseMode09Strings(cmd: "090A", pidByte: 0x0A)
        return VehicleInfoMode09(vin: vin, calibrationIDs: calIDs, ecuNames: ecuNames)
    }

    private func parseMode09Strings(cmd: String, pidByte: UInt8) async -> [String] {
        guard let bytes = try? await queryHexBytes(cmd, expectedHeaderByte: 0x49, header: "7DF"),
              bytes.count > 3, bytes[1] == pidByte else {
            return []
        }
        // bytes[2] is message/item count; remaining bytes are ASCII chunks (often 16-20 chars, null-padded)
        let asciiBytes = bytes.dropFirst(3).map { ($0 >= 0x20 && $0 <= 0x7E) ? $0 : 0x20 }
        let raw = String(bytes: asciiBytes, encoding: .ascii) ?? ""
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? [] : [trimmed]
    }

    /// Queries Mode 01 supported PID bitmasks (`0100`, `0120`, `0140`).
    /// Targets `7E0` (ECM) first so multi-ECU responses from `7E1` (TCM) don't shadow the ECM bitmask,
    /// then merges `7E1` and falls back to `7DF` broadcast if needed.
    public func scanSupportedMode01PIDs() async -> Set<UInt8> {
        var supported = Set<UInt8>()
        for hdr in ["7E0", "7E1"] {
            var ecuPIDs = Set<UInt8>()
            for (cmd, base) in [("0100", UInt8(0x00)), ("0120", UInt8(0x20)), ("0140", UInt8(0x40))] {
                guard let bytes = try? await queryHexBytes(cmd, expectedHeaderByte: 0x41, header: hdr),
                      bytes.count >= 6 else {
                    AppLogger.shared.debug(.scan, "\(hdr) \(cmd) -> no bitmask")
                    continue
                }
                let maskBytes = Array(bytes[2..<6])
                let found = PIDRegistry.parseSupportedBitmask(basePID: base, dataBytes: maskBytes)
                ecuPIDs.formUnion(found)
            }
            supported.formUnion(ecuPIDs)
            let hexList = ecuPIDs.sorted().map { String(format: "%02X", $0) }.joined(separator: ",")
            AppLogger.shared.info(.scan, "\(hdr) Mode 01 scan: \(ecuPIDs.count) PIDs [\(hexList)]")
        }
        if supported.isEmpty {
            AppLogger.shared.warn(.scan, "7E0/7E1 scan empty; falling back to 7DF broadcast")
            for (cmd, base) in [("0100", UInt8(0x00)), ("0120", UInt8(0x20)), ("0140", UInt8(0x40))] {
                guard let bytes = try? await queryHexBytes(cmd, expectedHeaderByte: 0x41, header: "7DF"),
                      bytes.count >= 6 else {
                    continue
                }
                let maskBytes = Array(bytes[2..<6])
                supported.formUnion(PIDRegistry.parseSupportedBitmask(basePID: base, dataBytes: maskBytes))
            }
        }
        try? await setTargetECU(header: "7DF")
        return supported
    }

    /// Probes Hyundai i20 BC3 / BI3 CAN ECUs (`7E0` ECM, `7E1` TCM/iMT, `7D1` ABS/ESC, `7C6` Cluster, `7A0` BCM/TPMS, `7D4` MDPS, `7B3` A/C).
    public func probeECUs() async -> [ECUProbeResult] {
        let targets: [(String, String)] = [
            ("7E0", "ECM (Engine 1.0 T-GDI)"),
            ("7E1", "TCM / iMT Clutch"),
            ("7D1", "ABS / ESC / VSM"),
            ("7C6", "Cluster (IPC)"),
            ("7A0", "BCM / SJB / TPMS"),
            ("7D4", "MDPS (Power Steering)"),
            ("7B3", "FATC (Climate Control)"),
        ]
        var results: [ECUProbeResult] = []
        for (hdr, name) in targets {
            _ = try? await setTargetECU(header: hdr)
            let resp = (try? await sendRaw("1001", timeout: 1.5)) ?? ""
            let upper = resp.uppercased()
            let ok = !upper.contains("NO DATA") && !upper.contains("ERROR") && !upper.isEmpty && !upper.contains("?")
            var detail = ok ? "Online" : "No response"
            if ok, let partBytes = try? await queryHexBytes("22F187", expectedHeaderByte: 0x62, header: hdr), partBytes.count > 3 {
                let ascii = String(bytes: partBytes.dropFirst(3).filter { $0 >= 0x20 && $0 <= 0x7E }, encoding: .ascii) ?? ""
                if !ascii.isEmpty { detail = "Part: \(ascii)" }
            }
            results.append(ECUProbeResult(header: hdr, ecuName: name, responded: ok, summary: detail))
            AppLogger.shared.info(.scan, "ECU probe \(hdr) (\(name)): \(detail)")
        }
        try? await setTargetECU(header: "7DF")
        return results
    }

    /// Applies adaptive timing (`ATAT1`/`ATAT2`) and ELM327 timeout (`ATSTxx`) for faster clone polling.
    public func applySpeedProfile(_ profile: ELMSpeedProfile) async {
        _ = try? await sendRaw(profile.adaptiveTimingCmd, timeout: 1.5)
        _ = try? await sendRaw(profile.timeoutCmd, timeout: 1.5)
    }

    /// Queries multiple Mode 01 PIDs in batches of up to 6 PIDs per CAN frame (`01 0C 0D 05 ...`),
    /// targeting `7E0` (ECM) by default so `7E9` (TCM) cannot shadow or abort engine PIDs,
    /// with automatic fallback to single-frame hinted (`01xx1`) or standard (`01xx`) queries.
    public func queryMode01Batch(
        _ pids: [OBDPIDDefinition],
        useBatch: Bool = true,
        singleFrameHint: Bool = true,
        header: String = "7E0"
    ) async -> [UInt8: Double] {
        guard !pids.isEmpty else { return [:] }
        var out: [UInt8: Double] = [:]

        if useBatch && pids.count > 1 {
            let chunkSize = 6
            var idx = 0
            while idx < pids.count {
                if Task.isCancelled { break }
                let chunk = Array(pids[idx..<min(idx + chunkSize, pids.count)])
                let cmd = "01" + chunk.map { String(format: "%02X", $0.id) }.joined()
                if let bytes = try? await queryHexBytes(cmd, expectedHeaderByte: 0x41, header: header),
                   bytes.count > 2 {
                    let parsed = Self.decodeBatchMode01Response(bytes: bytes, expectedPIDs: chunk)
                    if !parsed.isEmpty {
                        for (k, v) in parsed { out[k] = v }
                        idx += chunkSize
                        continue
                    }
                }
                // Fallback for clones/ECUs that reject multi-PID Mode 01
                for pid in chunk {
                    if Task.isCancelled { break }
                    if let val = await querySingleMode01(pid, singleFrameHint: singleFrameHint, header: header) {
                        out[pid.id] = val
                    }
                }
                idx += chunkSize
            }
            return out
        }

        for pid in pids {
            if Task.isCancelled { break }
            if let val = await querySingleMode01(pid, singleFrameHint: singleFrameHint, header: header) {
                out[pid.id] = val
            }
        }
        return out
    }

    private func querySingleMode01(_ pid: OBDPIDDefinition, singleFrameHint: Bool, header: String = "7E0") async -> Double? {
        if singleFrameHint {
            let hintedCmd = pid.command + "1"
            if let bytes = try? await queryHexBytes(hintedCmd, expectedHeaderByte: 0x41, header: header),
               bytes.count >= 2 + pid.byteLength,
               let val = pid.decode(Array(bytes.dropFirst(2))) {
                return val
            }
        }
        if let bytes = try? await queryHexBytes(pid.command, expectedHeaderByte: 0x41, header: header),
           bytes.count >= 2 + pid.byteLength {
            return pid.decode(Array(bytes.dropFirst(2)))
        }
        return nil
    }

    private static func decodeBatchMode01Response(bytes: [UInt8], expectedPIDs: [OBDPIDDefinition]) -> [UInt8: Double] {
        guard bytes.first == 0x41 else { return [:] }
        let byID = Dictionary(uniqueKeysWithValues: expectedPIDs.map { ($0.id, $0) })
        var out: [UInt8: Double] = [:]
        var i = 1
        while i < bytes.count {
            let pidByte = bytes[i]
            i += 1
            guard let def = byID[pidByte], i + def.byteLength <= bytes.count else {
                break
            }
            let slice = Array(bytes[i..<(i + def.byteLength)])
            if let val = def.decode(slice) {
                out[pidByte] = val
            }
            i += def.byteLength
        }
        return out
    }
}
