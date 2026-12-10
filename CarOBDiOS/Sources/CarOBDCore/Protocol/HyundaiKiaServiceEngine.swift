import Foundation

extension DTCDecoder {
    /// Decodes UDS Service `0x19 0x02` (`ReadDTCInformation` / reportDTCByStatusMask) payloads.
    /// Format after `59 02 <statusAvailabilityMask>`: repeating 4-byte `[DTC_Hi, DTC_Mid, DTC_Low/FTB, Status]` records.
    public static func decodeUDS1902(bytes: [UInt8]) -> [DiagnosticTroubleCode] {
        guard bytes.count >= 7, bytes[0] == 0x59, bytes[1] == 0x02 else {
            return []
        }
        var results: [DiagnosticTroubleCode] = []
        var i = 3
        while i + 3 < bytes.count {
            let b0 = bytes[i]
            let b1 = bytes[i + 1]
            let ftb = bytes[i + 2]
            let status = bytes[i + 3]
            i += 4
            if b0 == 0 && b1 == 0 { continue }

            if let single = decode(bytes: [b0, b1]).first {
                let ftbHex = ftb != 0 ? String(format: "-%02X", ftb) : ""
                let statusInfo = String(format: " [Status 0x%02X]", status)
                results.append(DiagnosticTroubleCode(
                    code: "\(single.code)\(ftbHex)",
                    description: "\(single.description)\(statusInfo)"
                ))
            }
        }
        return results
    }
}

/// Hyundai/Kia UDS SecurityAccess (`0x27`) seed-to-key challenge-response generators.
public enum HyundaiKiaSeedKey {
    /// Lookup table from `HyundaiKiaKnownSeedKeyBase` (`#US 20400`).
    public static let knownSeedKeyPairs: [String: String] = [
        "0017": "00B8",
        "0055": "02AB",
        "007A": "03D6",
        "003B": "01DF",
        "0003": "001A",
        "0069": "034D",
        "004F": "027B",
        "0028": "0144"
    ]

    /// `KiaUMCRDI27Generator` (`0x1039a20cc`): 35-round 32-bit LFSR with polynomial `0x77982990`.
    public static func umCrdiKey(fromSeedBytes seed: [UInt8]) -> [UInt8]? {
        guard seed.count >= 4 else { return nil }
        var key: UInt32 = (UInt32(seed[0]) << 24)
            | (UInt32(seed[1]) << 16)
            | (UInt32(seed[2]) << 8)
            | UInt32(seed[3])
        for _ in 0..<35 {
            let msbSet = (key & 0x8000_0000) != 0
            key = key &<< 1
            if msbSet {
                key ^= 0x7798_2990
            }
        }
        return [
            UInt8((key >> 24) & 0xFF),
            UInt8((key >> 16) & 0xFF),
            UInt8((key >> 8) & 0xFF),
            UInt8(key & 0xFF)
        ]
    }

    /// `KiaDashboardSeed27Generator` (`0x1039a1d1c`): Cluster (`7C6`) `27 01` -> `0x0C - UInt16BE(seed)`.
    public static func dashboard2701Key(fromSeedBytes seed: [UInt8]) -> [UInt8]? {
        guard seed.count >= 2 else { return nil }
        let hexKey = seed.prefix(2).map { String(format: "%02X", $0) }.joined()
        if let mapped = knownSeedKeyPairs[hexKey], let mVal = UInt16(mapped, radix: 16) {
            return [UInt8((mVal >> 8) & 0xFF), UInt8(mVal & 0xFF)]
        }
        let val = Int32((UInt16(seed[0]) << 8) | UInt16(seed[1]))
        let result = UInt16(bitPattern: Int16(truncatingIfNeeded: 0x0C &- val))
        return [UInt8((result >> 8) & 0xFF), UInt8(result & 0xFF)]
    }

    /// `KiaBCM27Generator.calc` (`0x1039a0cac`): 8-byte `27 11` 382-round cipher.
    public static func bcm2711Key(fromSeedBytes seed: [UInt8]) -> [UInt8]? {
        guard seed.count >= 8 else { return nil }
        var s = Array(seed.prefix(8))
        let xorSum = s.reduce(UInt8(0), ^)
        var pickCountdown = Int(xorSum) + 0x33
        var captured: [UInt8]?

        for _ in 0..<0x17E {
            let b5 = s[0], b4 = s[1], b6 = s[3], b7 = s[4], b8 = s[5], b9 = s[6], b10 = s[7]
            var u1 = UInt32(b5) &+ UInt32(b4)
            var u2 = ((u1 >> 7 & 1) | (u1 &* 2)) ^ UInt32(s[2])
            s[3] = UInt8(truncatingIfNeeded: u2)

            u1 = u2 &+ UInt32(b4)
            var u3 = ((u1 >> 6 & 3) | (u1 &* 4)) ^ UInt32(b6)
            s[4] = UInt8(truncatingIfNeeded: u3)

            u1 = u3 &+ u2
            u1 = ((u1 >> 3 & 0x1F) | (u1 &* 0x20)) ^ UInt32(b7)
            s[5] = UInt8(truncatingIfNeeded: u1)

            u2 = ((u1 &+ u3) >> 1 & 0x7F | ((u1 &+ u3) &* 0x80)) ^ UInt32(b8)
            s[6] = UInt8(truncatingIfNeeded: u2)

            u1 = ((u2 &+ u1) >> 5 & 7 | ((u2 &+ u1) &* 8)) ^ UInt32(b9)
            s[7] = UInt8(truncatingIfNeeded: u1)

            u2 = ((u1 &+ u2) >> 2 & 0x3F | ((u1 &+ u2) &* 0x40)) ^ UInt32(b10)
            s[0] = UInt8(truncatingIfNeeded: u2)

            u1 = u2 &+ u1
            u1 = ((u1 >> 4 & 0xF) | (u1 &* 0x10)) ^ UInt32(b5)
            s[1] = UInt8(truncatingIfNeeded: u1)

            u3 = u1 &+ u3
            s[2] = UInt8(truncatingIfNeeded: ((u3 >> 5 & 7) | (u3 &* 8))) ^ b4

            if pickCountdown == 0 {
                captured = s
            }
            pickCountdown -= 1
        }
        return captured ?? s
    }

    /// Computes a Hyundai/Kia `27` key from a `67 <level> <seed...>` positive response.
    public static func computeKey(header: String, subFunction: UInt8, seedBytes: [UInt8]) -> [UInt8]? {
        let hdr = header.uppercased()
        if hdr == "7A0" || subFunction == 0x11, seedBytes.count >= 8 {
            return bcm2711Key(fromSeedBytes: seedBytes)
        }
        if hdr == "7C6" || seedBytes.count == 2 {
            return dashboard2701Key(fromSeedBytes: seedBytes)
        }
        if seedBytes.count >= 4 {
            return umCrdiKey(fromSeedBytes: seedBytes)
        }
        return nil
    }
}

public struct ServiceOption: Codable, Identifiable, Hashable, Sendable {
    public let title: String
    public let valueHex: String
    public let readExpected: String

    public var id: String { "\(title):\(valueHex)" }
}

public struct ServiceRoutine: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let category: String
    public let name: String
    public let description: String
    public let notes: String
    public let requestHeader: String
    public let responseHeader: String
    public let openSession: String
    public let closeSession: String
    public let readCommand: String
    public let writePrefix: String
    public let preRead: String
    public let preWrite: String
    public let postWrite: String
    public let timingATST: String
    public let hasCurrentState: Bool
    public let valueType: Int
    public let multiChangeID: Bool
    public let sbi: Int
    public let dl: Int
    public let mul: Double
    public let ofs: Double
    public let sig: Bool
    public let rbs: Bool
    public let options: [ServiceOption]

    public var isReadOnly: Bool {
        writePrefix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct ServiceExecutionResult: Sendable {
    public let succeeded: Bool
    public let summary: String
    public let log: [String]
}

public enum HyundaiKiaServiceEngine {
    public static func loadRoutines() -> [ServiceRoutine] {
        guard let url = CarOBDResources.bundle.url(forResource: "hyundai_kia_service_routines", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            return []
        }
        return decodeRoutines(data)
    }

    public static func decodeRoutines(_ data: Data) -> [ServiceRoutine] {
        (try? JSONDecoder().decode([ServiceRoutine].self, from: data)) ?? []
    }

    public static func readState(
        for routine: ServiceRoutine,
        session: ELM327Session,
        safetyContext: OBDSafetyContext = OBDSafetyContext(
            safeReadOnlyMode: true, vehicleSpeedKmh: 0, batteryVoltage: nil
        )
    ) async -> (hex: String, decodedLabel: String?) {
        guard !routine.readCommand.isEmpty else { return ("", nil) }
        do {
            try await session.setTargetECU(header: routine.requestHeader, receiveFilter: routine.responseHeader)
            if !routine.openSession.isEmpty {
                for cmd in routine.openSession.split(separator: ";").map(String.init) where !cmd.isEmpty {
                    try OBDSafetyGuard.validateRawCommand(cmd, context: safetyContext)
                    _ = try? await session.sendRaw(cmd, timeout: 2.0,
                                                   header: routine.requestHeader, receiveFilter: routine.responseHeader,
                                                   safetyContext: safetyContext)
                }
            }
            let payload = try await session.queryStrippedPayload(command: routine.readCommand, header: routine.requestHeader)
            let hex = payload.map { String(format: "%02X", $0) }.joined(separator: " ")

            var label: String?
            // Match BIT:<byte>:<bit>=<0|1> expectations used in kiabcm / kiadashboardvariant
            for opt in routine.options where opt.readExpected.hasPrefix("BIT:") || opt.valueHex.hasPrefix("BIT:") {
                let expr = opt.readExpected.hasPrefix("BIT:") ? opt.readExpected : opt.valueHex
                if let matched = matchBitExpression(expr, payload: payload), matched {
                    label = opt.title
                    break
                }
            }
            if label == nil && routine.valueType == 1 && !payload.isEmpty {
                let sbi = max(0, routine.sbi)
                let len = min(4, max(1, routine.dl))
                if sbi + len <= payload.count {
                    var val = 0
                    for i in 0..<len {
                        let byteIdx = routine.rbs ? (sbi + len - 1 - i) : (sbi + i)
                        val = (val << 8) | Int(payload[byteIdx])
                    }
                    let scaled = Double(val) * routine.mul + routine.ofs
                    label = String(format: "%.0f", scaled)
                }
            }
            try? await session.setTargetECU(header: "7DF")
            return (hex, label)
        } catch {
            try? await session.setTargetECU(header: "7DF")
            return ("", nil)
        }
    }

    public static func execute(
        routine: ServiceRoutine,
        option: ServiceOption?,
        customValueHex: String? = nil,
        session: ELM327Session,
        safetyContext: OBDSafetyContext = OBDSafetyContext(
            safeReadOnlyMode: true, vehicleSpeedKmh: 0, batteryVoltage: nil
        )
    ) async -> ServiceExecutionResult {
        var logs: [String] = []
        do {
            guard !routine.isReadOnly else {
                throw ELM327Error.unexpectedResponse("Read-only service routine cannot be executed as a write operation.")
            }
            try OBDSafetyGuard.validateWriteOperation(named: "Service: \(routine.name)", context: safetyContext)
            logs.append("Target ECU \(routine.requestHeader) (\(CAN11bitHelper.ecuName(forHeader: routine.requestHeader)))")
            try await session.setTargetECU(header: routine.requestHeader, receiveFilter: routine.responseHeader)
            if !routine.timingATST.isEmpty {
                _ = try? await session.sendRaw("ATST\(routine.timingATST)", timeout: 1.5)
            }

            if !routine.openSession.isEmpty {
                for cmd in routine.openSession.split(separator: ";").map(String.init) where !cmd.isEmpty {
                    try OBDSafetyGuard.validateRawCommand(cmd, context: safetyContext)
                    let resp = try await session.sendRaw(cmd, timeout: 2.5,
                                                         header: routine.requestHeader, receiveFilter: routine.responseHeader,
                                                         safetyContext: safetyContext)
                    logs.append("> \(cmd) => \(compactResp(resp))")
                }
            }

            if !routine.preWrite.isEmpty {
                for cmd in routine.preWrite.split(separator: ";").map(String.init) where !cmd.isEmpty {
                    try OBDSafetyGuard.validateRawCommand(cmd, context: safetyContext)
                }
                try await performPreWriteSecurityIfNeeded(
                    routine: routine, logs: &logs, session: session, safetyContext: safetyContext
                )
            }

            let writeCmd: String
            let writtenPayloadHex: String
            var originalBackupHex: String?
            let rawInput = (customValueHex?.isEmpty == false ? customValueHex! : (option?.valueHex ?? ""))
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if rawInput.hasPrefix("BIT:"), !routine.readCommand.isEmpty {
                let current = try await session.queryStrippedPayload(command: routine.readCommand, header: routine.requestHeader)
                originalBackupHex = current.map { String(format: "%02X", $0) }.joined()
                guard let patched = applyBitPatch(rawInput, to: current) else {
                    try? await session.setTargetECU(header: "7DF")
                    return ServiceExecutionResult(succeeded: false, summary: "Failed to patch bitfield against ECU data", log: logs)
                }
                let patchedHex = patched.map { String(format: "%02X", $0) }.joined()
                writtenPayloadHex = patchedHex
                writeCmd = "\(routine.writePrefix)\(patchedHex)"
            } else {
                if !routine.readCommand.isEmpty, routine.hasCurrentState, !routine.id.hasPrefix("restore_") {
                    if let current = try? await session.queryStrippedPayload(command: routine.readCommand, header: routine.requestHeader) {
                        originalBackupHex = current.map { String(format: "%02X", $0) }.joined()
                    }
                }
                writtenPayloadHex = rawInput
                writeCmd = "\(routine.writePrefix)\(rawInput)"
            }

            if let orig = originalBackupHex, !orig.isEmpty, !routine.id.hasPrefix("restore_") {
                CodingBackupStore.append(CodingBackupRecord(
                    routineId: routine.id,
                    routineName: routine.name,
                    ecuHeader: routine.requestHeader,
                    openSession: routine.openSession,
                    preWrite: routine.preWrite,
                    readCommand: routine.readCommand,
                    writePrefix: routine.writePrefix,
                    originalHex: orig,
                    writtenHex: writtenPayloadHex
                ))
                logs.append("Backup saved: \(orig)")
            }

            try OBDSafetyGuard.validateRawCommand(writeCmd, context: safetyContext)
            let writeResp = try await session.sendRaw(writeCmd, timeout: 4.0,
                                                      header: routine.requestHeader, receiveFilter: routine.responseHeader,
                                                      safetyContext: safetyContext)
            logs.append("> \(writeCmd) => \(compactResp(writeResp))")

            if let frames = ISOTPAssembler.assembleCANFrames(writeResp, requestHeader: routine.requestHeader).first?.payload ?? ISOTPAssembler.assembleHexLines(writeResp),
               let neg = CAN11bitHelper.negativeResponseDescription(from: frames) {
                logs.append("ERROR: \(neg)")
                try? await session.setTargetECU(header: "7DF")
                return ServiceExecutionResult(succeeded: false, summary: neg, log: logs)
            }

            if !routine.postWrite.isEmpty {
                for cmd in routine.postWrite.split(separator: ";").map(String.init) where !cmd.isEmpty {
                    try OBDSafetyGuard.validateRawCommand(cmd, context: safetyContext)
                    let resp = try? await session.sendRaw(cmd, timeout: 2.5,
                                                          header: routine.requestHeader, receiveFilter: routine.responseHeader,
                                                          safetyContext: safetyContext)
                    logs.append("> \(cmd) => \(compactResp(resp ?? ""))")
                }
            }

            if !routine.closeSession.isEmpty {
                try OBDSafetyGuard.validateRawCommand(routine.closeSession, context: safetyContext)
                _ = try? await session.sendRaw(routine.closeSession, timeout: 2.0,
                                                header: routine.requestHeader, receiveFilter: routine.responseHeader,
                                                safetyContext: safetyContext)
            }
            try? await session.setTargetECU(header: "7DF")
            return ServiceExecutionResult(succeeded: true, summary: "Routine completed: \(option?.title ?? routine.name)", log: logs)
        } catch {
            try? await session.setTargetECU(header: "7DF")
            logs.append("FAILED: \(error.localizedDescription)")
            return ServiceExecutionResult(succeeded: false, summary: error.localizedDescription, log: logs)
        }
    }

    private static func performPreWriteSecurityIfNeeded(
        routine: ServiceRoutine,
        logs: inout [String],
        session: ELM327Session,
        safetyContext: OBDSafetyContext
    ) async throws {
        let steps = routine.preWrite.split(separator: ";").map { String($0).uppercased() }.filter { !$0.isEmpty }
        var lastSeed: [UInt8] = []
        var lastSeedLevel: UInt8 = 0x01

        for step in steps {
            if step == "2701" || step == "2711" {
                lastSeedLevel = UInt8(step.suffix(2), radix: 16) ?? 0x01
                let payload = try await session.queryHexBytes(
                    step, expectedHeaderByte: 0x67, header: routine.requestHeader,
                    safetyContext: safetyContext
                )
                lastSeed = Array(payload.dropFirst(2))
                let seedHex = lastSeed.map { String(format: "%02X", $0) }.joined()
                logs.append("> \(step) Seed = \(seedHex)")
            } else if step == "2702" || step == "2712" {
                guard let keyBytes = HyundaiKiaSeedKey.computeKey(header: routine.requestHeader, subFunction: lastSeedLevel, seedBytes: lastSeed) else {
                    throw ELM327Error.negativeResponse("Unable to derive SecurityAccess key for seed \(lastSeed)")
                }
                let keyHex = keyBytes.map { String(format: "%02X", $0) }.joined()
                let cmd = "\(step)\(keyHex)"
                let resp = try await session.sendRaw(cmd, timeout: 2.5,
                                                     header: routine.requestHeader, receiveFilter: routine.responseHeader,
                                                     safetyContext: safetyContext)
                logs.append("> \(cmd) => \(compactResp(resp))")
                if let bytes = ISOTPAssembler.assembleCANFrames(resp, requestHeader: routine.requestHeader).first?.payload ?? ISOTPAssembler.assembleHexLines(resp),
                   let neg = CAN11bitHelper.negativeResponseDescription(from: bytes) {
                    throw ELM327Error.negativeResponse(neg)
                }
            } else {
                let resp = try await session.sendRaw(step, timeout: 2.0,
                                                     header: routine.requestHeader, receiveFilter: routine.responseHeader,
                                                     safetyContext: safetyContext)
                logs.append("> \(step) => \(compactResp(resp))")
            }
        }
    }

    /// Evaluates `BIT:<byte>:<bit>=<0|1>` against stripped payload.
    private static func matchBitExpression(_ expr: String, payload: [UInt8]) -> Bool? {
        let parts = expr.dropFirst(4).split(separator: "=")
        guard parts.count == 2,
              let expectedBit = Int(parts[1]) else { return nil }
        let loc = parts[0].split(separator: ":")
        guard loc.count == 2,
              let byteIdx = Int(loc[0]),
              let bitIdx = Int(loc[1]),
              byteIdx >= 0, byteIdx < payload.count else { return nil }
        let actualBit = (payload[byteIdx] >> (bitIdx & 7)) & 1
        return Int(actualBit) == expectedBit
    }

    private static func applyBitPatch(_ expr: String, to bytes: [UInt8]) -> [UInt8]? {
        let parts = expr.dropFirst(4).split(separator: "=")
        guard parts.count == 2,
              let newBit = Int(parts[1]) else { return nil }
        let loc = parts[0].split(separator: ":")
        guard loc.count == 2,
              let byteIdx = Int(loc[0]),
              let bitIdx = Int(loc[1]),
              byteIdx >= 0, byteIdx < bytes.count else { return nil }
        var out = bytes
        let mask = UInt8(1 << (bitIdx & 7))
        if newBit == 0 {
            out[byteIdx] &= ~mask
        } else {
            out[byteIdx] |= mask
        }
        return out
    }

    private static func compactResp(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: ">", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
