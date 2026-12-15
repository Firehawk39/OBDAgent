import Foundation

public final class MockTransport: OBDTransport {
    public private(set) var isConnected: Bool = false
    public let dynamicSimulation: Bool
    private var currentHeader: String = "7DF"
    private var headersEnabled: Bool = false
    private var startDate = Date()

    public init(dynamicSimulation: Bool = false) {
        self.dynamicSimulation = dynamicSimulation
    }

    public func connect() async throws {
        isConnected = true
        currentHeader = "7DF"
        headersEnabled = false
        startDate = Date()
    }

    public func disconnect() async {
        isConnected = false
    }

    public func sendAndReceive(_ command: String, timeout: TimeInterval = 2.0) async throws -> String {
        guard isConnected else { throw OBDTransportError.notConnected }
        let cmd = command.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")
            .uppercased()

        if cmd == "ATZ" { return "ELM327 v1.5\r>" }
        if cmd == "ATRV" { return "14.1V\r>" }
        if cmd == "ATH1" { headersEnabled = true; return "OK\r>" }
        if cmd == "ATH0" { headersEnabled = false; return "OK\r>" }
        if cmd.hasPrefix("ATSH") {
            currentHeader = String(cmd.dropFirst(4))
            return "OK\r>"
        }
        if cmd == "ATAR" {
            currentHeader = "7DF"
            return "OK\r>"
        }
        if cmd.hasPrefix("AT") {
            return "OK\r>"
        }

        // Support ELM327 single-frame hint (e.g., 010C1 -> 010C) and multi-PID Mode 01 batching (e.g., 010C0D0549)
        if cmd.hasPrefix("01") && cmd.count == 5 && cmd.hasSuffix("1") {
            let base = String(cmd.prefix(4))
            if base != cmd {
                return try await sendAndReceive(base, timeout: timeout)
            }
        }
        if cmd.hasPrefix("01") && cmd.count > 4 && (cmd.count - 2) % 2 == 0 {
            var payload: [UInt8] = [0x41]
            let hex = String(cmd.dropFirst(2))
            var idx = hex.startIndex
            while idx < hex.endIndex {
                let next = hex.index(idx, offsetBy: 2)
                let pidStr = String(hex[idx..<next])
                if let pidByte = UInt8(pidStr, radix: 16), let sample = mockMode01Bytes(for: pidByte) {
                    payload.append(pidByte)
                    payload.append(contentsOf: sample)
                }
                idx = next
            }
            if payload.count > 1 {
                return formatPayload("7E8", payload)
            }
        }

        // Standard OBD-II (7DF / 7E0)
        switch (currentHeader, cmd) {
        case (_, "0100"): return formatPayload("7E8", [0x41, 0x00, 0xBE, 0x3E, 0xA8, 0x13])
        case (_, "0101"): return formatPayload("7E8", [0x41, 0x01, 0x01, 0x07, 0xE5, 0x00]) // MIL OFF, 1 DTC, Spark, supported ready
        case (_, "010C"): return formatPayload("7E8", [0x41, 0x0C] + mockMode01Bytes(for: 0x0C)!)
        case (_, "010D"): return formatPayload("7E8", [0x41, 0x0D] + mockMode01Bytes(for: 0x0D)!)
        case (_, "0105"): return formatPayload("7E8", [0x41, 0x05] + mockMode01Bytes(for: 0x05)!)
        case (_, "0111"): return formatPayload("7E8", [0x41, 0x11] + mockMode01Bytes(for: 0x11)!)
        case (_, "0134"): return formatPayload("7E8", [0x41, 0x34, 0x80, 0x00, 0x80, 0x00])
        case (_, "03"):   return formatPayload("7E8", [0x43, 0x01, 0x01, 0x33, 0x00, 0x00, 0x00]) // P0133
        case (_, "04"):   return formatPayload("7E8", [0x44])
        case (_, "0902"):
            return formatPayload("7E8", [0x49, 0x02, 0x01] + Array("1HGCM82633A004352".utf8))
        case (_, "0904"):
            return formatPayload("7E8", [0x49, 0x04, 0x01] + Array("BI3-10TGDI-SIM01".utf8))
        case (_, "090A"):
            return formatPayload("7E8", [0x49, 0x0A, 0x01] + Array("ECM-EngineControl".utf8))
        case (_, "020C00"):
            return formatPayload("7E8", [0x42, 0x0C, 0x00, 0x1A, 0xF8]) // Freeze frame RPM 1726
        case (_, "020500"):
            return formatPayload("7E8", [0x42, 0x05, 0x00, 0x7B])       // Freeze frame ECT 83 °C
        case (_, "0601"):
            return formatPayload("7E8", [0x46, 0x01, 0x01, 0x0A, 0x00, 0x90, 0x00, 0x50, 0x01, 0x00])

        // UDS Multi-ECU DTC Read (19 02 09)
        case ("7E0", "190209"):
            return formatPayload("7E8", [0x59, 0x02, 0xFF, 0x01, 0x33, 0x00, 0x2F]) // P0133
        case ("7E1", "190209"):
            return formatPayload("7E9", [0x59, 0x02, 0xFF, 0x17, 0x45, 0x00, 0x28]) // P1745
        case ("7D1", "190209"):
            return formatPayload("7D9", [0x59, 0x02, 0xFF]) // Clean ABS
        case ("7C6", "190209"):
            return formatPayload("7CE", [0x59, 0x02, 0xFF]) // Clean Cluster
        case ("7A0", "190209"):
            return formatPayload("7A8", [0x59, 0x02, 0xFF]) // Clean BCM

        // Hyundai i20 (BI3) 1.0 T-GDI Extended PIDs
        case ("7E0", "22E001"): return formatPayload("7E8", Self.mock22E001Payload())
        case ("7E0", "22E002"): return formatPayload("7E8", Self.mock22E002Payload())
        case ("7E0", "22E003"): return formatPayload("7E8", Self.mock22E003Payload())
        case ("7E0", "22E009"): return formatPayload("7E8", Self.mock22E009Payload())
        case ("7E0", "22E00A"): return formatPayload("7E8", Self.mock22E00APayload())
        case ("7E0", "22E00D"): return formatPayload("7E8", Self.mock22E00DPayload())
        case ("7E1", "2201A4"): return formatPayload("7E9", Self.mock2201A4Payload())
        case ("7D1", "220104"): return formatPayload("7D9", Self.mock220104Payload())
        case ("7C6", "22B002"): return formatPayload("7CE", Self.mock22B002Payload())

        // Hyundai/Kia Service & Security routines
        case ("7E1", "1003"): return formatPayload("7E9", [0x50, 0x03, 0x00, 0x32, 0x01, 0xF4])
        case ("7E1", "3101F00301"): return formatPayload("7E9", [0x71, 0x01, 0xF0, 0x03, 0x00])
        case ("7E1", "3101F00302"): return formatPayload("7E9", [0x71, 0x01, 0xF0, 0x03, 0x00])
        case ("7C6", "1003"): return formatPayload("7CE", [0x50, 0x03])
        case ("7C6", "2701"): return formatPayload("7CE", [0x67, 0x01, 0x00, 0x17])
        case ("7C6", let c) where c.hasPrefix("2702"): return formatPayload("7CE", [0x67, 0x02])
        case ("7C6", "220070"): return formatPayload("7CE", [0x62, 0x00, 0x70, 0x01])
        case ("7C6", let c) where c.hasPrefix("2E00"): return formatPayload("7CE", [0x6E, 0x00, 0x70])
        case ("7E0", "11FA"), ("7E0", "117A"): return formatPayload("7E8", [0x51, 0xFA])
        case (_, let c) where c == "1003" || c == "1090" || c == "1001" || c == "3E00" || c == "14FFFFFF":
            let rx = CAN11bitHelper.expectedResponseHeaders(forRequestHeader: currentHeader).first ?? "7E8"
            let sid = UInt8(c.prefix(2), radix: 16) ?? 0x10
            return formatPayload(rx, [sid &+ 0x40])

        default:
            return "NO DATA\r>"
        }
    }

    private func formatPayload(_ canHeader: String, _ bytes: [UInt8]) -> String {
        if !headersEnabled {
            return bytes.map { String(format: "%02X", $0) }.joined(separator: " ") + "\r>"
        }
        if bytes.count <= 7 {
            let lenByte = UInt8(bytes.count)
            var padded = bytes
            while padded.count < 7 { padded.append(0xAA) }
            let line = "\(canHeader) " + ([lenByte] + padded).map { String(format: "%02X", $0) }.joined(separator: " ")
            return line + "\r>"
        }
        // Multi-frame ISO-TP encoding (10 xx FF + 21..2F CFs)
        var lines: [String] = []
        let lenHi = UInt8(0x10 | ((bytes.count >> 8) & 0x0F))
        let lenLo = UInt8(bytes.count & 0xFF)
        let ffData = Array(bytes.prefix(6))
        lines.append("\(canHeader) " + ([lenHi, lenLo] + ffData).map { String(format: "%02X", $0) }.joined(separator: " "))

        var offset = 6
        var seq: UInt8 = 1
        while offset < bytes.count {
            let chunk = Array(bytes[offset..<min(offset + 7, bytes.count)])
            var paddedChunk = chunk
            while paddedChunk.count < 7 { paddedChunk.append(0xAA) }
            let pci = UInt8(0x20 | (seq & 0x0F))
            lines.append("\(canHeader) " + ([pci] + paddedChunk).map { String(format: "%02X", $0) }.joined(separator: " "))
            offset += 7
            seq = (seq + 1) & 0x0F
        }
        return lines.joined(separator: "\r") + "\r>"
    }

    // Realistic Hyundai i20 BI3 1.0 T-GDI UDS payloads (prefixed with 62 xx yy echo)
    private static func mock22E001Payload() -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 52)
        b[0] = 0x62; b[1] = 0xE0; b[2] = 0x01
        // SBI after stripping 3-byte echo: 4 -> +3 = 7
        b[3 + 4] = 207 // ~14.10V (207 * 17.37 / 255)
        b[3 + 5] = 185 // ~12.60V at IGN on
        b[3 + 34] = 186 // 91.5°C Oil temp (186 * 0.75 - 48)
        // SBI=40, DL=2, RBS=1, MUL=234.38, DIV=10000, OFS=-273.15 -> raw=15500 (~90.1°C)
        b[3 + 40] = 0x8C; b[3 + 41] = 0x3C
        // SBI=44, DL=2, RBS=1, SIG=1 -> 2850 hPa / 2.85 bar
        b[3 + 44] = 0x22; b[3 + 45] = 0x0B
        // SBI=46, DL=2, RBS=1, MUL=100/10000 -> raw=4500 (45%)
        b[3 + 46] = 0x94; b[3 + 47] = 0x11
        return b
    }

    private static func mock22E002Payload() -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 52)
        b[0] = 0x62; b[1] = 0xE0; b[2] = 0x02
        // Injector PW SBI=22,24,26 DL=2 RBS=1 MUL=0.8192 (~1800 = 1474 ms/us)
        b[3 + 22] = 0x08; b[3 + 23] = 0x07
        b[3 + 24] = 0x10; b[3 + 25] = 0x07
        b[3 + 26] = 0x0A; b[3 + 27] = 0x07
        // GPF differential pressure SBI=46 DL=2 RBS=1 MUL=780/10000 -> raw=200 (15.6 hPa)
        b[3 + 46] = 0xC8; b[3 + 47] = 0x00
        return b
    }

    private static func mock22E003Payload() -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 46)
        b[0] = 0x62; b[1] = 0xE0; b[2] = 0x03
        // Boost actual SBI=35, desired SBI=39 (DL=2, RBS=1, MUL=0.078) -> raw=16000 (1248 hPa)
        b[3 + 35] = 0x80; b[3 + 36] = 0x3E
        b[3 + 39] = 0xA0; b[3 + 40] = 0x3E
        return b
    }

    private static func mock22E009Payload() -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 58)
        b[0] = 0x62; b[1] = 0xE0; b[2] = 0x09
        // GPF temps SBI=36,38 DL=2 RBS=1 MUL=0.1 OFS=-40 -> raw=4200 (380°C)
        b[3 + 36] = 0x68; b[3 + 37] = 0x10
        b[3 + 38] = 0x50; b[3 + 39] = 0x10
        b[3 + 40] = 2 // GPF Charge state
        // Odometer 4B DL=4 BE * 0.001 km -> SBI=49 -> 18450 km = 18_450_000 (0x011989B0)
        b[3 + 49] = 0x01; b[3 + 50] = 0x19; b[3 + 51] = 0x89; b[3 + 52] = 0xB0
        return b
    }

    private static func mock22E00APayload() -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 36)
        b[0] = 0x62; b[1] = 0xE0; b[2] = 0x0A
        b[3 + 20] = 0xFE // -2 * 0.75 = -1.5 deg retard
        b[3 + 21] = 0xFF // -0.75 deg
        b[3 + 22] = 0x00 // 0 deg
        b[3 + 28] = 0x02 // +1.5 deg adapt
        b[3 + 29] = 0x01
        b[3 + 30] = 0x01
        return b
    }

    private static func mock22E00DPayload() -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 18)
        b[0] = 0x62; b[1] = 0xE0; b[2] = 0x0D
        return b // 0 misfires
    }

    private static func mock2201A4Payload() -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 38)
        b[0] = 0x62; b[1] = 0x01; b[2] = 0xA4
        // Input shaft 1 RPM SBI=9 DL=2 BE MUL=0.1 -> 17200 = 1720 RPM (0x4330)
        b[3 + 9] = 0x43; b[3 + 10] = 0x30
        // Input shaft 2 RPM SBI=11 DL=2 BE -> 1250 RPM (0x30D4)
        b[3 + 11] = 0x30; b[3 + 12] = 0xD4
        // Gear ratio SBI=13 DL=2 BE * 64 / 65535 -> ~1.5 -> raw=1536 (0x0600)
        b[3 + 13] = 0x06; b[3 + 14] = 0x00
        // Clutch 2 slip SBI=17 DL=2 BE * 0.25 -> 12 RPM -> 48 (0x0030)
        b[3 + 17] = 0x00; b[3 + 18] = 0x30
        // Engine torque SBI=20 (U) -> 32% (82), Odd gear And(U,15)=3? Wait U=20, V=21, X=23, Y=24!
        b[3 + 20] = 0x33 // U: torque 20%, Odd shaft = 3
        b[3 + 21] = 0x04 // V: Even shaft = 4
        b[3 + 23] = 0x03 // X: Current gear = 3
        b[3 + 24] = 0x04 // Y: Next gear = 4
        // Clutch 1 & 2 Temp SBI=29,31 DL=2 BE SIG=1 -> 68°C, 71°C
        b[3 + 29] = 0x00; b[3 + 30] = 68
        b[3 + 31] = 0x00; b[3 + 32] = 71
        return b
    }

    private static func mock220104Payload() -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 20)
        b[0] = 0x62; b[1] = 0x01; b[2] = 0x04
        b[3 + 11] = 60; b[3 + 12] = 60; b[3 + 13] = 60; b[3 + 14] = 60
        return b
    }

    private static func mock22B002Payload() -> [UInt8] {
        var b = [UInt8](repeating: 0, count: 24)
        b[0] = 0x62; b[1] = 0xB0; b[2] = 0x02
        b[3 + 4] = 63 // 63 / 2 = 31.5 L Fuel Level (RL=19 satisfied since stripped count = 21)
        // Odometer 3B at SBI=6..8 -> 18450 km = 0x004812
        b[3 + 6] = 0x00; b[3 + 7] = 0x48; b[3 + 8] = 0x12
        return b
    }

    private func mockMode01Bytes(for pid: UInt8) -> [UInt8]? {
        if !dynamicSimulation {
            return Self.staticMode01Bytes(for: pid)
        }
        let t = Date().timeIntervalSince(startDate)
        // Smooth 24s driving cycle: idle -> pull -> cruise -> decel -> idle
        let cycle = (sin(t * 0.26) + 1.0) * 0.5 // 0.0 ... 1.0
        let micro = sin(t * 1.9) * 0.04
        let drive = min(1.0, max(0.0, cycle + micro))
        let gearWave = abs(sin(t * 0.65))

        switch pid {
        case 0x04: // Load 18%..86%
            let load = 18.0 + drive * 68.0
            return [UInt8(min(255, max(0, Int((load * 255.0 / 100.0).rounded()))))]
        case 0x05: // Coolant 78..90 °C
            let ect = 82.0 + sin(t * 0.08) * 6.0
            return [UInt8(min(255, max(0, Int((ect + 40.0).rounded()))))]
        case 0x0B: // MAP 34..190 kPa (boost spooling)
            let mapKpa = 36.0 + drive * 148.0 + gearWave * 10.0
            return [UInt8(min(255, max(0, Int(mapKpa.rounded()))))]
        case 0x0C: // RPM 820..4650 rpm
            let rpm = 850.0 + drive * 2600.0 + gearWave * 1100.0
            let raw = UInt16(min(65535, max(0, Int((rpm * 4.0).rounded()))))
            return [UInt8(raw >> 8), UInt8(raw & 0xFF)]
        case 0x0D: // Speed 0..104 km/h
            let spd = max(0.0, (drive - 0.08) / 0.92) * 104.0
            return [UInt8(min(255, max(0, Int(spd.rounded()))))]
        case 0x0F: // Intake Air Temp 28..38 °C
            let iat = 32.0 + sin(t * 0.12) * 5.0
            return [UInt8(min(255, max(0, Int((iat + 40.0).rounded()))))]
        case 0x11: // Optional actual throttle body; read only in full-recording scope
            let tps = 12.0 + drive * 64.0
            return [UInt8(min(255, max(0, Int((tps * 255.0 / 100.0).rounded()))))]
        case 0x33: // Baro 101 kPa
            return [0x65]
        case 0x42: // Voltage 14.1..14.5 V
            let v = 14.25 + sin(t * 0.7) * 0.20
            let raw = UInt16(min(65535, max(0, Int((v * 1000.0).rounded()))))
            return [UInt8(raw >> 8), UInt8(raw & 0xFF)]
        default:
            return Self.staticMode01Bytes(for: pid)
        }
    }

    private static func staticMode01Bytes(for pid: UInt8) -> [UInt8]? {
        switch pid {
        case 0x04: return [0x45]             // ~27% load
        case 0x05: return [0x7B]             // 83 °C
        case 0x0B: return [0x65]             // 101 kPa
        case 0x0C: return [0x1A, 0xF8]       // 1726 rpm
        case 0x0D: return [0x3C]             // 60 km/h
        case 0x0F: return [0x46]             // 30 °C
        case 0x11: return [0x40]             // ~25% actual throttle
        case 0x34: return [0x80, 0x00, 0x80, 0x00] // lambda=1.0 (14.7 AFR), 0.0 mA
        case 0x42: return [0x37, 0x14]       // 14.10 V
        case 0x45: return [0x20]             // ~12% relative throttle
        case 0x47: return [0x20]             // ~12% absolute throttle B
        case 0x49: return [0x40]             // ~25% accelerator pedal, shown as Throttle
        case 0x4C: return [0x20]             // ~12% commanded throttle actuator
        default: return nil
        }
    }
}
