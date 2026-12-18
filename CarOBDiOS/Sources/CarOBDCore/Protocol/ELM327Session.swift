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

/// Serialises access to the single adapter. Requests may be tagged `latency`
/// (the dashboard fast lane) so they preempt already-queued `bulk` work
/// (slow-lane tier reads, custom UDS groups) instead of waiting behind it —
/// measured: an untagged FIFO permit let one 0.61s `22E001` slow-lane read
/// push the fast lane's ~0.4s cycle past 7s.
private actor AdapterCommandPermit {
    private var occupied = false
    private var latencyWaiters: [CheckedContinuation<Void, Never>] = []
    private var bulkWaiters: [CheckedContinuation<Void, Never>] = []

    func acquire(priority: ELM327Session.RequestPriority = .bulk) async {
        if !occupied {
            occupied = true
            return
        }
        await withCheckedContinuation { continuation in
            switch priority {
            case .latency: latencyWaiters.append(continuation)
            case .bulk: bulkWaiters.append(continuation)
            }
        }
    }

    /// Attempts to take the permit without joining the waiting queue.
    /// Returns false if another transaction currently holds it.
    func tryAcquire() -> Bool {
        if occupied { return false }
        occupied = true
        return true
    }

    var isHeld: Bool { occupied }

    func release() {
        if !latencyWaiters.isEmpty {
            latencyWaiters.removeFirst().resume()
        } else if !bulkWaiters.isEmpty {
            bulkWaiters.removeFirst().resume()
        } else {
            occupied = false
        }
    }
}

public struct CustomPIDTextChanges: Sendable {
    public let current: [String: String]
    public let updated: [String: String]
    public let removed: Set<String>
}

/// Thread-safe line collector for `collectMonitorSample` — the transport's
/// stream handler fires on the BLE queue, not the session actor.
private final class MonitorLineBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []
    private let cap = 4000

    func append(_ line: String) {
        lock.lock()
        if storage.count < cap { storage.append(line) }
        lock.unlock()
    }

    var lines: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

public actor ELM327Session {
    /// Adapter access priority. `.latency` marks the dashboard fast lane so it
    /// preempts queued bulk work on the single adapter permit; `.bulk` (the
    /// default) covers slow-lane tier reads, custom UDS groups and diagnostics.
    public enum RequestPriority: Sendable { case bulk, latency }

    private let transport: OBDTransport
    private let commandPermit = AdapterCommandPermit()
    public nonisolated let traceRecorder = SessionTraceRecorder()
    public nonisolated let profile: SessionProfile
    private var currentHeader: String
    private var currentFlowControlHeader: String = ""
    private var flowControlDataConfigured = false
    private var currentReceiveFilter: String?
    private var lastCustomTextValues: [String: String] = [:]
    private var customTextUpdates: [String: String] = [:]
    private var customTextRemovals: Set<String> = []
    private var lastTesterPresentAt: Date?
    /// Wall-clock durations of recent *successful* 3-PID Mode 01 batches.
    /// Used to derive a timeout that fits this adapter instead of hard-coding
    /// one: a fast clone settles near 0.8s, a slow one near 2.0s.
    private var recentMode01BatchDurations: [TimeInterval] = []
    private var needsBufferResync = false

    public init(transport: OBDTransport, profile: SessionProfile = .hyundaiI20BI3) {
        self.transport = transport
        self.profile = profile
        self.currentHeader = profile.defaultHeader
    }

    public func connect() async throws {
        needsBufferResync = false
        try await transport.connect()
    }

    public func disconnect() async {
        await transport.disconnect()
        currentHeader = profile.defaultHeader
        currentFlowControlHeader = ""
        flowControlDataConfigured = false
        currentReceiveFilter = nil
        lastTesterPresentAt = nil
        recentMode01BatchDurations.removeAll()
        AppLogger.shared.info(.obd, "Session disconnected")
    }

    /// Initializes the adapter using the selected session profile.
    @discardableResult
    public func initialize() async throws -> String {
        try await connect()
        let z = try await sendRaw("ATZ", timeout: 3.0)
        for cmd in profile.adapter.initializationCommands {
            _ = try? await sendRaw(cmd, timeout: profile.adapter.defaultTimeoutSeconds)
        }
        let protocolResponse = (try? await sendRaw(
            "ATSP\(profile.adapter.preferredProtocol)", timeout: profile.adapter.defaultTimeoutSeconds
        )) ?? ""
        if protocolResponse.uppercased().contains("?") || protocolResponse.uppercased().contains("ERROR") {
            if let fallback = profile.adapter.fallbackProtocol {
                _ = try? await sendRaw("ATSP\(fallback)", timeout: profile.adapter.defaultTimeoutSeconds)
                AppLogger.shared.warn(.obd, "ATSP\(profile.adapter.preferredProtocol) rejected (\(protocolResponse)); fell back to ATSP\(fallback)")
            }
        }
        currentHeader = profile.defaultHeader
        currentFlowControlHeader = ""
        flowControlDataConfigured = false
        currentReceiveFilter = nil
        lastTesterPresentAt = nil
        recentMode01BatchDurations.removeAll()
        AppLogger.shared.info(.obd, "ELM initialized for \(profile.displayName): \(z)")
        return z
    }

    public func sendRaw(_ command: String, timeout: TimeInterval = 2.0,
                        header: String? = nil, receiveFilter: String? = nil,
                        safetyContext: OBDSafetyContext = OBDSafetyContext(
                            safeReadOnlyMode: true, vehicleSpeedKmh: 0, batteryVoltage: nil
                        )) async throws -> String {
        await commandPermit.acquire()
        do {
            if let header {
                try await setTargetECUUnlocked(header: header, receiveFilter: receiveFilter)
            }
            let response = try await sendRawUnlocked(command, timeout: timeout, safetyContext: safetyContext)
            await commandPermit.release()
            return response
        } catch {
            await commandPermit.release()
            throw error
        }
    }

    private func sendRawUnlocked(_ command: String, timeout: TimeInterval,
                                 safetyContext: OBDSafetyContext = OBDSafetyContext(
                                    safeReadOnlyMode: true, vehicleSpeedKmh: 0, batteryVoltage: nil
                                 )) async throws -> String {
        try OBDSafetyGuard.validateRawCommand(command, context: safetyContext)
        if Task.isCancelled { throw CancellationError() }
        if needsBufferResync && command.uppercased() != "ATZ" {
            needsBufferResync = false
            // Drain any late-arriving bytes from a timed-out command up to a fresh '>' prompt.
            _ = try? await transport.sendAndReceive("ATI", timeout: 0.35)
        }
        let response: String
        do {
            response = try await transport.sendAndReceive(command, timeout: timeout)
        } catch let error as OBDTransportError {
            if case .timeout = error {
                needsBufferResync = true
            }
            throw error
        }
        if command.uppercased() == "ATZ" {
            needsBufferResync = false
        }
        traceRecorder.append(SessionTraceEntry(
            profileID: profile.id,
            transport: String(describing: type(of: transport)),
            header: currentHeader,
            command: command,
            response: response
        ))
        return response
    }

    /// Configures transmit CAN header + ISO-TP manual flow control (`ATFCSH`/`ATFCSD300000`/`ATFCSM1`)
    /// matching ISO-TP 11-bit CAN flow-control header mapping.
    public func setTargetECU(header: String, receiveFilter: String? = nil) async throws {
        await commandPermit.acquire()
        do {
            try await setTargetECUUnlocked(header: header, receiveFilter: receiveFilter)
            await commandPermit.release()
        } catch {
            await commandPermit.release()
            throw error
        }
    }

    private func setTargetECUUnlocked(header: String, receiveFilter: String?) async throws {
        let targetHeader = header.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let normalized = targetHeader.isEmpty ? profile.defaultHeader : targetHeader
        let configuredReceiveFilter = receiveFilter
            ?? profile.ecuProfiles.first(where: { $0.header.uppercased() == normalized })?.receiveFilter

        if normalized != currentHeader {
            _ = try await sendRawUnlocked("ATSH\(normalized)", timeout: 2.0)
            currentHeader = normalized
        }

        if normalized == profile.defaultHeader {
            if !currentFlowControlHeader.isEmpty || currentReceiveFilter != nil {
                if !currentFlowControlHeader.isEmpty {
                    await sendAdapterCommand("ATFCSM0")
                    flowControlDataConfigured = false
                }
                await sendAdapterCommand("ATAR")
                currentFlowControlHeader = ""
            }
            currentReceiveFilter = nil
        } else {
            if currentFlowControlHeader != normalized {
                if profile.adapter.supportsManualFlowControl {
                    // ATFCSD/ATFCSM are global adapter settings — send them once
                    // per session instead of on every header switch. Only
                    // ATFCSH<hdr> must track the active transmit header.
                    if !flowControlDataConfigured {
                        await sendAdapterCommand("ATFCSD\(profile.adapter.flowControlData)")
                        await sendAdapterCommand("ATFCSM\(profile.adapter.flowControlMode)")
                        flowControlDataConfigured = true
                    }
                    await sendAdapterCommand("ATFCSH\(normalized)")
                }
                currentFlowControlHeader = normalized
            }
            if profile.adapter.supportsReceiveFiltering {
                let newFilter = configuredReceiveFilter?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                if newFilter != currentReceiveFilter {
                    if let newFilter, !newFilter.isEmpty {
                        await sendAdapterCommand("ATCRA\(newFilter)")
                        currentReceiveFilter = newFilter
                    } else {
                        if currentReceiveFilter != nil { await sendAdapterCommand("ATAR") }
                        currentReceiveFilter = nil
                    }
                }
            }
        }
    }

    /// Sends an adapter configuration command without throwing; failures are
    /// logged so stale flow-control/filter state is observable instead of silent.
    private func sendAdapterCommand(_ command: String) async {
        do {
            _ = try await sendRawUnlocked(command, timeout: 1.5)
        } catch {
            AppLogger.shared.warn(.obd, "\(command) failed: \(error.localizedDescription)")
        }
    }

    /// Queries a standard OBD-II or AT-backed hex command, returning full response bytes INCLUDING positive-response SID/PID.
    public func queryHexBytes(_ command: String, expectedHeaderByte: UInt8? = nil,
                              expectedResponsePrefix: [UInt8] = [],
                              header: String = "",
                              receiveFilter: String? = nil,
                              timeoutSeconds: TimeInterval? = nil,
                              priority: RequestPriority = .bulk,
                              safetyContext: OBDSafetyContext = OBDSafetyContext(
                                safeReadOnlyMode: true, vehicleSpeedKmh: 0, batteryVoltage: nil
                              )) async throws -> [UInt8] {
        let targetHeader = header.isEmpty ? profile.defaultHeader : header
        await commandPermit.acquire(priority: priority)
        let resp: String
        do {
            try await setTargetECUUnlocked(header: targetHeader, receiveFilter: receiveFilter)
            resp = try await sendRawUnlocked(
                command, timeout: timeoutSeconds ?? profile.polling.requestTimeoutSeconds,
                safetyContext: safetyContext
            )
            await commandPermit.release()
        } catch {
            await commandPermit.release()
            throw error
        }
        if resp.uppercased().contains("NO DATA") {
            throw ELM327Error.noData(command)
        }

        let matchesExpected: ([UInt8]) -> Bool = { payload in
            if !expectedResponsePrefix.isEmpty {
                return payload.count >= expectedResponsePrefix.count
                    && Array(payload.prefix(expectedResponsePrefix.count)) == expectedResponsePrefix
            }
            if let expected = expectedHeaderByte {
                return payload.first == expected
            }
            return true
        }

        // Prefer ATH1 CAN 11-bit frame assembly when headers are present
        let canFrames = ISOTPAssembler.assembleCANFrames(resp, requestHeader: targetHeader)
        if let matching = canFrames.first(where: { matchesExpected($0.payload) }) ?? canFrames.first {
            if let neg = CAN11bitHelper.negativeResponseDescription(from: matching.payload) {
                throw ELM327Error.negativeResponse(neg)
            }
            if !matchesExpected(matching.payload) {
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
        if !matchesExpected(bytes) {
            throw ELM327Error.unexpectedResponse(resp)
        }
        return bytes
    }

    /// Sends a command and returns the response payload with echoed service/PID bytes ALREADY stripped.
    public func queryStrippedPayload(command: String, header: String = "", expectedPositiveSID: UInt8? = nil,
                                     receiveFilter: String? = nil,
                                     timeoutSeconds: TimeInterval? = nil,
                                     safetyContext: OBDSafetyContext = OBDSafetyContext(
                                        safeReadOnlyMode: true, vehicleSpeedKmh: 0, batteryVoltage: nil
                                     )) async throws -> [UInt8] {
        let full = try await queryHexBytes(command, expectedHeaderByte: expectedPositiveSID,
                                           header: header, receiveFilter: receiveFilter,
                                           timeoutSeconds: timeoutSeconds,
                                           safetyContext: safetyContext)
        return ISOTPAssembler.stripEcho(from: full, command: command)
    }

    public func queryCustomPID(_ pid: CustomPIDDefinition) async throws -> Double? {
        let payload = try await queryStrippedPayload(command: pid.command, header: pid.effectiveHeader)
        let value = pid.decode(payload)
        traceRecorder.annotateLatest(profileID: profile.id, header: pid.effectiveHeader,
                                     command: pid.command, decoder: "CustomPIDDefinition[\(pid.name)]", value: value)
        return value
    }

    /// Polls a list of CustomPIDDefinitions efficiently by grouping identical `(Header, Command)` requests
    /// (groups PIDs by header and command to minimize bus requests).
    ///
    /// `requestTimeoutSeconds` defaults to the profile's full request timeout and
    /// enables retries (correct for one-shot diagnostics). The polling lanes pass
    /// a short timeout instead, which also disables retries: holding the single
    /// adapter permit for `timeout × (retryCount + 1)` — up to ~6s with the
    /// profile defaults — stalls the fast lane behind one unanswered PID.
    public func queryCustomPIDs(_ pids: [CustomPIDDefinition],
                                requestTimeoutSeconds: TimeInterval? = nil) async -> [String: Double] {
        customTextUpdates = [:]
        customTextRemovals = []
        var results: [String: Double] = [:]
        var order: [String] = []
        var buckets: [String: (header: String, command: String, pids: [CustomPIDDefinition])] = [:]
        let timeout = requestTimeoutSeconds ?? profile.polling.requestTimeoutSeconds
        let retryCount = requestTimeoutSeconds == nil ? profile.polling.retryCount : 0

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
            var payload: [UInt8]?
            for attempt in 0...retryCount {
                if Task.isCancelled { break }
                if let response = try? await queryStrippedPayload(
                    command: group.command, header: group.header,
                    timeoutSeconds: timeout
                ) {
                    payload = response
                    break
                }
                if attempt < retryCount && profile.polling.retryBackoffMilliseconds > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(profile.polling.retryBackoffMilliseconds) * 1_000_000)
                }
            }
            guard let payload else {
                continue
            }
            for pid in group.pids {
                if let decoded = pid.decodeValue(payload) {
                    switch decoded {
                    case .number(let value):
                        results[pid.id] = value
                        if lastCustomTextValues.removeValue(forKey: pid.id) != nil {
                            customTextRemovals.insert(pid.id)
                        }
                    case .text(let value):
                        lastCustomTextValues[pid.id] = value
                        customTextUpdates[pid.id] = value
                    }
                }
                traceRecorder.annotateLatest(profileID: profile.id, header: group.header,
                                             command: group.command, decoder: "CustomPIDDefinition[\(pid.name)]",
                                             value: pid.decode(payload))
            }
        }

        return results
    }

    public func customTextChanges() -> CustomPIDTextChanges {
        CustomPIDTextChanges(current: lastCustomTextValues, updated: customTextUpdates, removed: customTextRemovals)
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
        for cmd in ["0600", "0601", "0602", "0621", "0631", "0641"] {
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
            if out.isEmpty, !body.isEmpty {
                // ECU answered with a sparse/non-standard layout (e.g. 5-byte
                // records) — log the raw payload so it's diagnosable instead
                // of silently reporting 0 tests.
                AppLogger.shared.debug(.obd,
                    "Mode06 \(cmd) unparsed (\(body.count)B): \(body.map { String(format: "%02X", $0) }.joined(separator: " "))")
            }
        }
        return out
    }

    /// Scans both generic OBD-II (`7DF` Mode `03`) and Hyundai/Kia UDS ECUs (`7E0`, `7E1`, `7D1`, `7C6`, `7A0`) via `190209`.
    public func readMultiECUDTCs(headers: [String]? = nil) async -> [ECUDTCResult] {
        var ecuResults: [ECUDTCResult] = []
        let dtcSequence = profile.diagnosticSequences.first(where: { $0.id == "uds_dtcs" })
        let targets = headers ?? dtcSequence?.ecuHeaders ?? ["7E0", "7E1", "7D1", "7C6", "7A0"]
        let dtcCommand = dtcSequence?.commands.first ?? "190209"

        if let mode03 = try? await queryHexBytes("03", expectedHeaderByte: 0x43, header: "7DF") {
            let dtcs = DTCDecoder.decode(bytes: Array(mode03.dropFirst(2)))
            if !dtcs.isEmpty {
                ecuResults.append(ECUDTCResult(header: "7DF", ecuName: "OBD-II Standard (Mode 03)", dtcs: dtcs))
            }
        }

        for hdr in targets {
            guard let bytes = try? await queryHexBytes(
                dtcCommand, expectedHeaderByte: dtcSequence?.expectedPositiveSID ?? 0x59, header: hdr,
                receiveFilter: dtcSequence?.receiveFilter
            ) else {
                continue
            }
            let dtcs = DTCDecoder.decodeUDS1902(bytes: bytes)
            ecuResults.append(ECUDTCResult(header: hdr, ecuName: CAN11bitHelper.ecuName(forHeader: hdr), dtcs: dtcs))
        }

        try? await setTargetECU(header: "7DF")
        return ecuResults
    }

    public func clearAllECUDTCs(
        headers: [String] = ["7E0", "7E1", "7D1", "7C6", "7A0"],
        safetyContext: OBDSafetyContext = OBDSafetyContext(
            safeReadOnlyMode: true, vehicleSpeedKmh: 0, batteryVoltage: nil
        )
    ) async {
        do {
            try OBDSafetyGuard.validateWriteOperation(named: "Clear diagnostic trouble codes", context: safetyContext)
            _ = try await queryHexBytes("04", header: profile.defaultHeader, safetyContext: safetyContext)
        } catch {
            AppLogger.shared.warn(.safety, "DTC clear blocked: \(error.localizedDescription)")
            return
        }
        for hdr in headers {
            _ = try? await sendRaw("14FFFFFF", timeout: 2.0, header: hdr, safetyContext: safetyContext)
        }
        try? await setTargetECU(header: profile.defaultHeader)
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
    /// Targets the configured engine ECU (7E0 for the i20 profile), then falls
    /// back to 7DF broadcast if the direct engine scan returns no supported PIDs.
    public func scanSupportedMode01PIDs() async -> Set<UInt8> {
        var supported = Set<UInt8>()
        let configuredEngineHeaders = profile.ecuProfiles
            .filter { $0.supportedRequests.isEmpty || $0.supportedRequests.contains("0100") }
            .map(\.header)
        // Mode 01 support is vehicle/engine data. Scanning the iMT TCU as if
        // it were a second engine ECU adds several no-data transactions before
        // the first dashboard update; use the configured engine ECU or 7E0.
        let targetHeaders = configuredEngineHeaders.isEmpty ? ["7E0"] : configuredEngineHeaders
        for hdr in targetHeaders {
            var ecuPIDs = Set<UInt8>()
            let configured = profile.ecuProfiles.first(where: { $0.header == hdr })?.supportedRequests ?? []
            let requests: [(String, UInt8)] = (configured.isEmpty ? ["0100", "0120", "0140"] : configured)
                .compactMap { command in
                    let normalized = command.filter { !$0.isWhitespace }.uppercased()
                    guard normalized.count == 4, normalized.hasPrefix("01"),
                          let base = UInt8(normalized.suffix(2), radix: 16) else { return nil }
                    return (normalized, base)
                }
            for (cmd, base) in requests {
                // The first request after ATSH/ATFCSH setup can be eaten by the
                // adapter (NO DATA). Retry so a single transient loss cannot
                // permanently hide an entire PID range for the session.
                var bytes: [UInt8]?
                for attempt in 0..<3 where bytes == nil {
                    bytes = try? await queryHexBytes(cmd, expectedHeaderByte: 0x41, header: hdr)
                    if bytes == nil, attempt < 2 {
                        try? await Task.sleep(nanoseconds: 150_000_000)
                    }
                }
                guard let bytes, bytes.count >= 6 else {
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
                var bytes: [UInt8]?
                for attempt in 0..<3 where bytes == nil {
                    bytes = try? await queryHexBytes(cmd, expectedHeaderByte: 0x41, header: profile.defaultHeader)
                    if bytes == nil, attempt < 2 {
                        try? await Task.sleep(nanoseconds: 150_000_000)
                    }
                }
                guard let bytes, bytes.count >= 6 else {
                    continue
                }
                let maskBytes = Array(bytes[2..<6])
                supported.formUnion(PIDRegistry.parseSupportedBitmask(basePID: base, dataBytes: maskBytes))
            }
        }
        try? await setTargetECU(header: profile.defaultHeader)
        return supported
    }

    /// Probes Hyundai i20 BI3 CAN ECUs (`7E0` ECM, `7E1` TCM/iMT, `7D1` ABS/ESC, `7C6` Cluster, `7A0` BCM/TPMS, `7D4` MDPS, `7B3` A/C).
    public func probeECUs() async -> [ECUProbeResult] {
        let defaults: [(String, String)] = [
            ("7E0", "ECM (Engine 1.0 T-GDI)"),
            ("7E1", "TCM / iMT Clutch"),
            ("7D1", "ABS / ESC / VSM"),
            ("7C6", "Cluster (IPC)"),
            ("7A0", "BCM / SJB / TPMS"),
            ("7D4", "MDPS (Power Steering)"),
            ("7B3", "FATC (Climate Control)"),
        ]
        let probeSequence = profile.diagnosticSequences.first(where: { $0.id == "ecu_probe" })
        let configuredTargets = probeSequence?.ecuHeaders ?? defaults.map(\.0)
        let targets: [(String, String)] = profile.ecuProfiles.isEmpty
            ? defaults.filter { configuredTargets.contains($0.0) }
            : profile.ecuProfiles.map { ($0.header, $0.name) }
        var results: [ECUProbeResult] = []
        for (hdr, name) in targets {
            let ecu = profile.ecuProfiles.first(where: { $0.header == hdr })
            let probeCommand = ecu?.probeCommand ?? probeSequence?.commands.first ?? "1001"
            let resp = (try? await sendRaw(probeCommand, timeout: 1.5, header: hdr,
                                           receiveFilter: ecu?.receiveFilter)) ?? ""
            let upper = resp.uppercased()
            let ok = !upper.contains("NO DATA") && !upper.contains("ERROR") && !upper.isEmpty && !upper.contains("?")
            var detail = ok ? "Online" : "No response"
            let identityCommand = ecu?.identityCommand ?? probeSequence?.commands.dropFirst().first ?? "22F187"
            if ok, !identityCommand.isEmpty,
               let partBytes = try? await queryHexBytes(identityCommand, expectedHeaderByte: 0x62, header: hdr),
               partBytes.count > 3 {
                let ascii = String(bytes: partBytes.dropFirst(3).filter { $0 >= 0x20 && $0 <= 0x7E }, encoding: .ascii) ?? ""
                if !ascii.isEmpty { detail = "Part: \(ascii)" }
            }
            results.append(ECUProbeResult(header: hdr, ecuName: name, responded: ok, summary: detail))
            AppLogger.shared.info(.scan, "ECU probe \(hdr) (\(name)): \(detail)")
        }
        try? await setTargetECU(header: profile.defaultHeader)
        return results
    }

    /// Diagnostic probe for ELM327 monitor modes (`ATMA`/`ATMR`/`ATMT`).
    /// Per the ELM327 datasheet, `ATMA` is *passive* bus monitoring — it prints
    /// every message seen on the OBD bus and cannot send requests; any single
    /// RS232 character aborts it. This captures every streamed line for
    /// `duration` seconds so we can verify on-car whether the clone honors
    /// ATMA and whether the bus broadcasts anything useful, then aborts
    /// monitoring and restores normal command mode.
    ///
    /// The command permit is held for the entire sample so polling lanes
    /// cannot inject characters that would abort the monitor early.
    /// Returns raw streamed lines — empty when the transport lacks streaming
    /// support or the clone ignores ATMA.
    @discardableResult
    public func collectMonitorSample(duration: TimeInterval = 3.0) async -> [String] {
        guard let streamTransport = transport as? OBDStreamTransport else { return [] }
        await commandPermit.acquire()
        let clamped = min(max(duration, 0.5), 15.0)
        let box = MonitorLineBox()
        streamTransport.streamLineHandler = { line in box.append(line) }
        // ATMA has no reliable "OK" — send it in normal command mode first;
        // clones that reject it reply "?" and simply produce an empty sample.
        _ = try? await sendRawUnlocked("ATMA", timeout: 1.5)
        await streamTransport.setStreamingMode(true)
        try? await Task.sleep(nanoseconds: UInt64(clamped * 1_000_000_000))
        // Any single character aborts monitoring — send a bare space (no CR)
        // so it isn't parsed as a command.
        await streamTransport.writeRawByte(0x20)
        // Let the adapter emit its '>' prompt, then leave streaming mode and
        // resync with a normal query so the session state stays coherent.
        try? await Task.sleep(nanoseconds: 200_000_000)
        await streamTransport.setStreamingMode(false)
        streamTransport.streamLineHandler = nil
        _ = try? await sendRawUnlocked("ATI", timeout: 1.5)
        await commandPermit.release()
        return box.lines
    }

    /// Applies adaptive timing (`ATAT1`/`ATAT2`) and ELM327 timeout (`ATSTxx`) for faster clone polling.
    public func applySpeedProfile(_ profile: ELMSpeedProfile) async {
        _ = try? await sendRaw(profile.adaptiveTimingCmd, timeout: 1.5)
        _ = try? await sendRaw(profile.timeoutCmd, timeout: 1.5)
    }

    /// Sends a keep-alive ("tester present") frame if one is due.
    ///
    /// Deadline-based and non-blocking: if the interval hasn't elapsed, or
    /// another adapter transaction currently holds the command permit, this
    /// returns immediately rather than queueing behind in-flight work. The
    /// request timeout is capped short so a missed keep-alive can't itself
    /// stall a polling lane; missed pings are logged, not retried, because
    /// the next tick will try again.
    public func sendTesterPresentIfDue(at date: Date = Date()) async {
        guard let command = profile.polling.testerPresentCommand,
              let interval = profile.polling.testerPresentIntervalSeconds,
              interval > 0 else { return }
        if let last = lastTesterPresentAt, date.timeIntervalSince(last) < interval { return }

        let acquired = await commandPermit.tryAcquire()
        guard acquired else { return }   // skip rather than queue; retry next tick

        let header = profile.polling.testerPresentHeader ?? profile.ecuProfiles.first?.header
        let timeout = min(profile.polling.requestTimeoutSeconds, 0.3)
        do {
            if let header {
                try await setTargetECUUnlocked(header: header, receiveFilter: nil)
            }
            _ = try await sendRawUnlocked(command, timeout: timeout)
            lastTesterPresentAt = date
        } catch {
            AppLogger.shared.warn(.obd, "Keepalive \(command) missed: \(error.localizedDescription)")
        }
        await commandPermit.release()
    }

    /// Cheap link check: can the adapter itself still answer a read-only
    /// identity command? Any response (even `?`) proves the adapter is
    /// present; only a transport error or timeout means it's gone. Used to
    /// distinguish a wedged/unplugged adapter from a silent vehicle bus.
    public func isAdapterResponsive() async -> Bool {
        await commandPermit.acquire()
        let response: String
        do {
            response = try await sendRawUnlocked("ATI", timeout: 1.5)
        } catch {
            await commandPermit.release()
            return false
        }
        await commandPermit.release()
        return !response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Timeout for a fast-lane Mode 01 batch, derived from this adapter's own
    /// recent successful batches: ~2× the p95 latency, clamped to 0.6–2.0s.
    /// Fewer than four samples falls back to 0.8s. Measured on a BI3 clone, a
    /// 3-PID batch succeeds in ~0.2s, so the 0.6s floor is still ~3× p95 while
    /// keeping a rare miss from costing a full second of fast-lane budget.
    public var adaptiveBatchTimeoutSeconds: TimeInterval {
        guard recentMode01BatchDurations.count >= 4 else { return 0.8 }
        let sorted = recentMode01BatchDurations.sorted()
        let index = min(sorted.count - 1, Int(Double(sorted.count) * 0.95))
        return min(2.0, max(0.6, sorted[index] * 2.0))
    }

    /// Queries multiple Mode 01 PIDs in batches of up to 3 PIDs per request (`01 0C 0D 05`),
    /// targeting `7E0` (ECM) by default so `7E9` (TCM) cannot shadow or abort engine PIDs,
    /// with automatic fallback to single-frame hinted (`01xx1`) or standard (`01xx`) queries.
    ///
    /// `requestTimeoutSeconds` bounds the batched request; `fallbackTimeoutSeconds`
    /// bounds each single-PID retry. Keeping the fallback shorter means a bad
    /// batch costs `batch + n × fallback` at worst instead of 7 × the batch budget.
    public func queryMode01Batch(
        _ pids: [OBDPIDDefinition],
        useBatch: Bool = true,
        singleFrameHint: Bool = true,
        header: String = "",
        requestTimeoutSeconds: TimeInterval? = nil,
        fallbackTimeoutSeconds: TimeInterval? = nil,
        priority: RequestPriority = .bulk
    ) async -> [UInt8: Double] {
        guard !pids.isEmpty else { return [:] }
        let targetHeader = header.isEmpty ? (profile.ecuProfiles.first?.header ?? "7E0") : header
        var out: [UInt8: Double] = [:]

        let batchTimeout = requestTimeoutSeconds ?? profile.polling.requestTimeoutSeconds
        let fallbackTimeout = fallbackTimeoutSeconds ?? min(batchTimeout, 0.8)

        if useBatch && pids.count > 1 {
            // Cap at 3 PIDs per request. Measured on a BI3 + ELM327 v2.1 clone:
            // 3-PID requests succeed; 4+ PIDs time out and force per-PID reads.
            // Whether a 3-PID reply itself needs ISO-TP multi-frame reassembly
            // depends on PID payload lengths; it is not always a single frame.
            let chunkSize = 3
            var idx = 0
            while idx < pids.count {
                if Task.isCancelled { break }
                let chunk = Array(pids[idx..<min(idx + chunkSize, pids.count)])
                let cmd = "01" + chunk.map { String(format: "%02X", $0.id) }.joined()
                var bytes: [UInt8]?
                var transportDead = false
                var linkGone = false
                let batchStartedAt = Date()
                do {
                    bytes = try await queryHexBytes(cmd, expectedHeaderByte: 0x41, header: targetHeader,
                                                    timeoutSeconds: batchTimeout, priority: priority)
                } catch let error as OBDTransportError {
                    switch error {
                    case .timeout: transportDead = true
                    case .notConnected: transportDead = true; linkGone = true
                    default: break
                    }
                } catch is CancellationError {
                    transportDead = true; linkGone = true
                } catch {
                    // NO DATA / negative response / decode failure → per-PID fallback
                }
                if let bytes, bytes.count > 2 {
                    let parsed = Self.decodeBatchMode01Response(bytes: bytes, expectedPIDs: chunk)
                    if !parsed.isEmpty {
                        recordBatchDuration(Date().timeIntervalSince(batchStartedAt))
                        for (k, v) in parsed {
                            out[k] = v
                            traceRecorder.annotateLatest(
                                profileID: profile.id, header: targetHeader, command: cmd,
                                decoder: "Mode01PID[\(String(format: "%02X", k))]", value: v
                            )
                        }
                        // Close the partial-batch gap: a truncated or reordered
                        // response can carry RPM and speed while dropping
                        // throttle/load. Retry only the PIDs that are missing.
                        for pid in chunk where parsed[pid.id] == nil {
                            if Task.isCancelled { break }
                            if let val = await querySingleMode01(
                                pid, singleFrameHint: singleFrameHint, header: targetHeader,
                                requestTimeoutSeconds: fallbackTimeout, priority: priority
                            ) {
                                out[pid.id] = val
                            }
                        }
                        idx += chunkSize
                        continue
                    }
                }
                if linkGone { break }
                // A timed-out batch does NOT mean each PID was rejected — on
                // cheap ELM327 clones multi-PID requests routinely time out
                // while single-PID reads succeed. Fall back to single reads so
                // the dashboard still gets data (verified: skipping this
                // fallback left the fast lane empty on a BI3 clone).
                if transportDead {
                    AppLogger.shared.debug(.poll, "Mode01 batch \(cmd) timed out; retrying \(chunk.count) PIDs individually")
                }
                // Fallback for clones/ECUs that reject multi-PID Mode 01
                for pid in chunk {
                    if Task.isCancelled { break }
                    if let val = await querySingleMode01(
                        pid, singleFrameHint: singleFrameHint, header: targetHeader,
                        requestTimeoutSeconds: fallbackTimeout, priority: priority
                    ) {
                        out[pid.id] = val
                    }
                }
                idx += chunkSize
            }
            return out
        }

        for pid in pids {
            if Task.isCancelled { break }
            if let val = await querySingleMode01(pid, singleFrameHint: singleFrameHint, header: targetHeader,
                                               requestTimeoutSeconds: requestTimeoutSeconds, priority: priority) {
                out[pid.id] = val
            }
        }
        return out
    }

    private func recordBatchDuration(_ seconds: TimeInterval) {
        guard seconds.isFinite, seconds > 0 else { return }
        recentMode01BatchDurations.append(seconds)
        if recentMode01BatchDurations.count > 12 {
            recentMode01BatchDurations.removeFirst(recentMode01BatchDurations.count - 12)
        }
    }

    private func querySingleMode01(_ pid: OBDPIDDefinition, singleFrameHint: Bool, header: String = "7E0",
                                   requestTimeoutSeconds: TimeInterval? = nil,
                                   priority: RequestPriority = .bulk) async -> Double? {
        if Task.isCancelled { return nil }
        let expectedPrefix: [UInt8] = [0x41, pid.id]
        if singleFrameHint {
            let hintedCmd = pid.command + "1"
            if let bytes = try? await queryHexBytes(hintedCmd, expectedHeaderByte: 0x41,
                                                    expectedResponsePrefix: expectedPrefix,
                                                    header: header,
                                                    timeoutSeconds: requestTimeoutSeconds, priority: priority),
               bytes.count >= 2 + pid.byteLength,
               bytes[0] == 0x41, bytes[1] == pid.id,
               let val = pid.decode(Array(bytes.dropFirst(2))) {
                traceRecorder.annotateLatest(profileID: profile.id, header: header, command: hintedCmd,
                                             decoder: "Mode01PID[\(String(format: "%02X", pid.id))]", value: val)
                return val
            }
        }
        if Task.isCancelled { return nil }
        if let bytes = try? await queryHexBytes(pid.command, expectedHeaderByte: 0x41,
                                                expectedResponsePrefix: expectedPrefix,
                                                header: header,
                                                timeoutSeconds: requestTimeoutSeconds, priority: priority),
           bytes.count >= 2 + pid.byteLength,
           bytes[0] == 0x41, bytes[1] == pid.id {
            let value = pid.decode(Array(bytes.dropFirst(2)))
            traceRecorder.annotateLatest(profileID: profile.id, header: header, command: pid.command,
                                         decoder: "Mode01PID[\(String(format: "%02X", pid.id))]", value: value)
            return value
        }
        return nil
    }

    private static func decodeBatchMode01Response(bytes: [UInt8], expectedPIDs: [OBDPIDDefinition]) -> [UInt8: Double] {
        guard bytes.first == 0x41, bytes.count >= 3 else { return [:] }
        let byID = Dictionary(uniqueKeysWithValues: expectedPIDs.map { ($0.id, $0) })
        // Reject stale/unrelated Mode 01 replies (e.g. 41 00 BE 3E supported-PID bitmasks).
        guard byID[bytes[1]] != nil else { return [:] }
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
