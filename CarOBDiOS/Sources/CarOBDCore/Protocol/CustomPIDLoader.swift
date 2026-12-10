import Foundation

public enum CustomPIDDecodedValue: Hashable, Sendable {
    case number(Double)
    case text(String)
}

public struct CustomPIDDefinition: Codable, Identifiable, Hashable, Sendable {
    public let customId: Int?
    public let header: String?
    public let formula: String
    public let units: Int?
    public let name: String
    public let shortName: String?
    public let ecu: String?
    public let command: String
    public let maximum: Double?
    public let minimum: Double?
    public let sbi: Int?
    public let dl: Int?
    public let mul: Double?
    public let div: Double?
    public let ofs: Double?
    public let sig: Bool?
    public let bit: Int?
    public let rbs: Bool?
    public let rl: Int?
    public let tp: Int?
    public let textValueTable: [String: String]?
    public let bcm: ProfileJSONValue?
    public let acm: ProfileJSONValue?

    public var id: String { "\(header ?? "7DF"):\(command):\(name)" }

    public var effectiveHeader: String {
        let trimmed = (header ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return trimmed.isEmpty ? "7DF" : trimmed
    }

    public var ecuCategory: String {
        if let ecu = ecu, !ecu.isEmpty { return ecu }
        if name.hasPrefix("[ECM]") { return "ECM" }
        if name.hasPrefix("[TCM]") { return "TCM (7DCT)" }
        if name.hasPrefix("[ABS]") { return "ABS" }
        if name.hasPrefix("[DASH]") { return "Instrument Cluster" }
        switch effectiveHeader {
        case "7E0": return "ECM"
        case "7E1": return "TCM"
        case "7D1": return "ABS"
        case "7C6": return "Instrument Cluster"
        case "7A0": return "BCM"
        default: return "OBD-II"
        }
    }

    public init(
        customId: Int? = nil,
        header: String? = "7DF",
        formula: String = "",
        units: Int? = 0,
        name: String,
        shortName: String? = nil,
        ecu: String? = nil,
        command: String,
        maximum: Double? = nil,
        minimum: Double? = nil,
        sbi: Int? = nil,
        dl: Int? = nil,
        mul: Double? = nil,
        div: Double? = nil,
        ofs: Double? = nil,
        sig: Bool? = nil,
        bit: Int? = nil,
        rbs: Bool? = nil,
        rl: Int? = nil,
        tp: Int? = nil,
        textValueTable: [String: String]? = nil,
        bcm: ProfileJSONValue? = nil,
        acm: ProfileJSONValue? = nil
    ) {
        self.customId = customId
        self.header = header
        self.formula = formula
        self.units = units
        self.name = name
        self.shortName = shortName
        self.ecu = ecu
        self.command = command
        self.maximum = maximum
        self.minimum = minimum
        self.sbi = sbi
        self.dl = dl
        self.mul = mul
        self.div = div
        self.ofs = ofs
        self.sig = sig
        self.bit = bit
        self.rbs = rbs
        self.rl = rl
        self.tp = tp
        self.textValueTable = textValueTable
        self.bcm = bcm
        self.acm = acm
    }

    enum CodingKeys: String, CodingKey {
        case customId = "Id"
        case header = "Header"
        case formula = "Formula"
        case units = "Units"
        case name = "Name"
        case shortName = "ShortName"
        case ecu = "ECU"
        case command = "Command"
        case maximum = "Maximum"
        case minimum = "Minimum"
        case sbi = "SBI"
        case dl = "DL"
        case mul = "MUL"
        case div = "DIV"
        case ofs = "OFS"
        case sig = "SIG"
        case bit = "BIT"
        case rbs = "RBS"
        case rl = "RL"
        case tp = "TP"
        case textValueTable = "TVV"
        case bcm = "BCM"
        case acm = "ACM"
    }

    public var unitLabel: String {
        Self.unitLabel(for: units)
    }

    /// Complete 1:1 mapping of all 112 standard OBD unit enum values (`0...111`).
    public static func unitLabel(for unitCode: Int?) -> String {
        guard let code = unitCode else { return "" }
        switch code {
        case 0: return ""
        case 1: return "km/h"
        case 2: return "mph"
        case 3: return "km"
        case 4: return "miles"
        case 5: return "kPa"
        case 6: return "rpm"
        case 7: return "°"
        case 8: return "g/s"
        case 9: return "kg/min"
        case 10: return "V"
        case 11: return "Pa"
        case 12: return "L/h"
        case 13: return "Nm"
        case 14: return "%"
        case 15: return "°C"
        case 16: return "°F"
        case 17: return "s"
        case 18: return "min"
        case 19: return "mA"
        case 20: return "m"
        case 21: return "ft"
        case 22: return "L/100km"
        case 23: return "MPG"
        case 24: return "L"
        case 25: return "gal"
        case 26: return "Ω"
        case 27: return "kΩ"
        case 28: return "MΩ"
        case 29: return "MHz"
        case 30: return "Hz"
        case 31: return "V/ms"
        case 32: return "Pa/s"
        case 33: return "kg/h"
        case 34: return "g/cyl"
        case 35: return "g/stroke"
        case 36: return "mm"
        case 37: return "lbs"
        case 38: return "g"
        case 39: return "mV/s"
        case 40: return "gpm"
        case 41: return "ppm"
        case 42: return "g"
        case 43: return "m/s²"
        case 44: return "ms"
        case 45: return "hp"
        case 46: return "kW"
        case 47: return "psi"
        case 48: return "bar"
        case 49: return "mV"
        case 50: return "km/L"
        case 51: return "µs"
        case 52: return "mbar"
        case 53: return "W"
        case 54: return "h"
        case 55: return "m³/h"
        case 56: return "mg/cyl"
        case 57: return "days"
        case 58: return "$"
        case 59: return "A"
        case 60: return "kWh"
        case 61: return "Wh"
        case 62: return "Ah"
        case 63: return "Hours"
        case 64: return "µs"
        case 65: return "g/L"
        case 66: return "kPsi"
        case 67: return "mm³"
        case 68: return "mg/stroke"
        case 69: return "hPa"
        case 70: return "revs"
        case 71: return "°/s"
        case 72: return "mm³/stroke"
        case 73: return "kHz"
        case 74: return "MPa"
        case 75: return "cm"
        case 76: return "mg/rev"
        case 77: return "mg"
        case 78: return "mg/m³"
        case 79: return "mΩ"
        case 80: return "mg/cyl"
        case 81: return "°CS"
        case 82: return "months"
        case 83: return "lbf·ft"
        case 84: return "m/s"
        case 85: return "K"
        case 86: return "in"
        case 87: return "atm"
        case 88: return "gph"
        case 89: return "g/min"
        case 90: return "lb/min"
        case 91: return "lb/s"
        case 92: return "lb/h"
        case 93: return "inHg"
        case 94: return "mmHg"
        case 95: return "km/kWh"
        case 96: return "kWh/100km"
        case 97: return "mi/kWh"
        case 98: return "kWh/100mi"
        case 99: return "MPGe"
        case 100: return "ATDC"
        case 101: return "BTDC"
        case 102: return "mg/h"
        case 103: return "/s"
        case 104: return "L/mm"
        case 105: return "/min"
        case 106: return "dB"
        case 107: return "L/s"
        case 108: return "L/min"
        case 109: return "mg/km"
        case 110: return "mg/s"
        case 111: return "g/h"
        default: return ""
        }
    }

    /// Decodes stripped response data bytes (after positive-response service/PID echo is removed)
    /// using standard CustomPID decode rules (`TP` = 0 Formula, 1 ByteSet/ReversedByteSet, 2 BitValue).
    public func decode(_ payload: [UInt8]) -> Double? {
        if let rl = rl, rl > 0, payload.count < rl {
            return nil
        }

        let hasFormula = !formula.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let mode = hasFormula ? 0 : (tp ?? 1)
        switch mode {
        case 0:
            guard !formula.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return FormulaEvaluator.evaluate(formula, bytes: payload)

        case 1:
            let start = sbi ?? 0
            guard start >= 0, start < payload.count else { return nil }
            let requestedLen = dl ?? 1
            let effectiveLen = min(4, requestedLen == 0 ? (payload.count - start) : requestedLen)
            guard effectiveLen >= 1, start + effectiveLen <= payload.count else { return nil }

            let isReversed = rbs ?? false
            let isSigned = sig ?? false
            let rawValue = Self.extractInteger(bytes: payload, start: start, length: effectiveLen, littleEndian: isReversed, signed: isSigned)

            let multiplier = mul ?? 1.0
            let divisor: Double
            if let d = div, d.isFinite, d != 0.0 {
                divisor = d
            } else {
                divisor = 1.0
            }
            let offset = ofs ?? 0.0
            return (rawValue * multiplier) / divisor + offset

        case 2:
            let start = sbi ?? 0
            guard start >= 0, start < payload.count else { return nil }
            let bitIndex = (bit ?? 0) & 0x1F
            return ((payload[start] >> bitIndex) & 1) != 0 ? 1.0 : 0.0

        default:
            return nil
        }
    }

    public func decodeValue(_ payload: [UInt8]) -> CustomPIDDecodedValue? {
        guard let numericValue = decode(payload), numericValue.isFinite else { return nil }
        if let table = textValueTable {
            let exactKey = String(numericValue)
            let integerKey = numericValue.isFinite && numericValue.rounded(.towardZero) == numericValue
                && numericValue >= Double(Int.min) && numericValue < Double(Int.max)
                ? String(Int(numericValue)) : ""
            if let text = table[exactKey] ?? table[integerKey] { return .text(text) }
        }
        return .number(numericValue)
    }

    private static func extractInteger(bytes: [UInt8], start: Int, length: Int, littleEndian: Bool, signed: Bool) -> Double {
        let b0 = UInt32(bytes[start])
        switch length {
        case 1:
            if signed {
                return Double(Int8(bitPattern: bytes[start]))
            }
            return Double(b0)

        case 2:
            let b1 = UInt32(bytes[start + 1])
            let combined: UInt16 = littleEndian
                ? UInt16((b1 << 8) | b0)
                : UInt16((b0 << 8) | b1)
            if signed {
                return Double(Int16(bitPattern: combined))
            }
            return Double(combined)

        case 3:
            let b1 = UInt32(bytes[start + 1])
            let b2 = UInt32(bytes[start + 2])
            let raw24: UInt32 = littleEndian
                ? ((b2 << 16) | (b1 << 8) | b0)
                : ((b0 << 16) | (b1 << 8) | b2)
            if signed, (raw24 & 0x0080_0000) != 0 {
                return Double(Int32(bitPattern: raw24 | 0xFF00_0000))
            }
            return Double(raw24)

        case 4:
            let b1 = UInt32(bytes[start + 1])
            let b2 = UInt32(bytes[start + 2])
            let b3 = UInt32(bytes[start + 3])
            let raw32: UInt32 = littleEndian
                ? ((b3 << 24) | (b2 << 16) | (b1 << 8) | b0)
                : ((b0 << 24) | (b1 << 16) | (b2 << 8) | b3)
            if signed {
                return Double(Int32(bitPattern: raw32))
            }
            return Double(raw32)

        default:
            return 0
        }
    }
}

public enum CustomPIDLoader {
    public static func availablePacks() -> [String] {
        guard let urls = CarOBDResources.bundle.urls(forResourcesWithExtension: "json", subdirectory: "CustomPIDs") else {
            return []
        }
        return urls.map { $0.deletingPathExtension().lastPathComponent }.sorted()
    }

    public static func loadPack(named name: String) -> [CustomPIDDefinition] {
        guard let url = CarOBDResources.bundle.url(forResource: name, withExtension: "json", subdirectory: "CustomPIDs"),
              let data = try? Data(contentsOf: url),
              let items = try? JSONDecoder().decode([CustomPIDDefinition].self, from: data) else {
            return []
        }
        return items
    }
}
