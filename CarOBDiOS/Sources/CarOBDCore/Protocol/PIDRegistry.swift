import Foundation

public struct OBDPIDDefinition: Identifiable, Hashable {
    public let id: UInt8
    public let name: String
    public let unit: String
    public let byteLength: Int
    public let decode: ([UInt8]) -> Double?

    public init(id: UInt8, name: String, unit: String, byteLength: Int = 1, decode: @escaping ([UInt8]) -> Double?) {
        self.id = id
        self.name = name
        self.unit = unit
        self.byteLength = byteLength
        self.decode = decode
    }

    public var command: String {
        String(format: "01%02X", id)
    }

    public static func == (lhs: OBDPIDDefinition, rhs: OBDPIDDefinition) -> Bool {
        lhs.id == rhs.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

public enum PIDRegistry {
    public static let standardPIDs: [OBDPIDDefinition] = [
        OBDPIDDefinition(id: 0x04, name: "Engine Load", unit: "%") { b in
            b.first.map { Double($0) * 100.0 / 255.0 }
        },
        OBDPIDDefinition(id: 0x05, name: "Coolant Temp", unit: "°C") { b in
            b.first.map { Double($0) - 40.0 }
        },
        OBDPIDDefinition(id: 0x06, name: "Short Term Fuel Trim B1", unit: "%") { b in
            b.first.map { (Double($0) - 128.0) * 100.0 / 128.0 }
        },
        OBDPIDDefinition(id: 0x07, name: "Long Term Fuel Trim B1", unit: "%") { b in
            b.first.map { (Double($0) - 128.0) * 100.0 / 128.0 }
        },
        OBDPIDDefinition(id: 0x0B, name: "Intake Manifold Pressure", unit: "kPa") { b in
            b.first.map { Double($0) }
        },
        OBDPIDDefinition(id: 0x0C, name: "Engine RPM", unit: "rpm", byteLength: 2) { b in
            guard b.count >= 2 else { return nil }
            return (Double(b[0]) * 256.0 + Double(b[1])) / 4.0
        },
        OBDPIDDefinition(id: 0x0D, name: "Vehicle Speed", unit: "km/h") { b in
            b.first.map { Double($0) }
        },
        OBDPIDDefinition(id: 0x0E, name: "Timing Advance", unit: "°") { b in
            b.first.map { (Double($0) / 2.0) - 64.0 }
        },
        OBDPIDDefinition(id: 0x0F, name: "Intake Air Temp", unit: "°C") { b in
            b.first.map { Double($0) - 40.0 }
        },
        OBDPIDDefinition(id: 0x10, name: "MAF Air Flow", unit: "g/s", byteLength: 2) { b in
            guard b.count >= 2 else { return nil }
            return (Double(b[0]) * 256.0 + Double(b[1])) / 100.0
        },
        OBDPIDDefinition(id: 0x11, name: "Throttle Position", unit: "%") { b in
            b.first.map { Double($0) * 100.0 / 255.0 }
        },
        OBDPIDDefinition(id: 0x15, name: "Oxygen sensor 2 Bank 1 Voltage", unit: "V", byteLength: 2) { b in
            b.first.map { Double($0) / 200.0 }
        },
        OBDPIDDefinition(id: 0x1F, name: "Engine Run Time", unit: "s", byteLength: 2) { b in
            guard b.count >= 2 else { return nil }
            return Double(b[0]) * 256.0 + Double(b[1])
        },
        OBDPIDDefinition(id: 0x21, name: "Distance w/ MIL On", unit: "km", byteLength: 2) { b in
            guard b.count >= 2 else { return nil }
            return Double(b[0]) * 256.0 + Double(b[1])
        },
        OBDPIDDefinition(id: 0x23, name: "Fuel Rail Gauge Pressure", unit: "kPa", byteLength: 2) { b in
            guard b.count >= 2 else { return nil }
            return (Double(b[0]) * 256.0 + Double(b[1])) * 10.0
        },
        OBDPIDDefinition(id: 0x24, name: "Oxygen sensor 1 Wide Range Equivalence ratio", unit: "", byteLength: 4) { b in
            guard b.count >= 2 else { return nil }
            return (Double(b[0]) * 256.0 + Double(b[1])) * 2.0 / 65536.0
        },
        OBDPIDDefinition(id: 0x2C, name: "Commanded EGR", unit: "%") { b in
            b.first.map { Double($0) * 100.0 / 255.0 }
        },
        OBDPIDDefinition(id: 0x2E, name: "Commanded EVAP Purge", unit: "%") { b in
            b.first.map { Double($0) * 100.0 / 255.0 }
        },
        OBDPIDDefinition(id: 0x2F, name: "Fuel Tank Level", unit: "%") { b in
            b.first.map { Double($0) * 100.0 / 255.0 }
        },
        OBDPIDDefinition(id: 0x30, name: "Warm-ups Since Clear", unit: "") { b in
            b.first.map { Double($0) }
        },
        OBDPIDDefinition(id: 0x31, name: "Distance Since Clear", unit: "km", byteLength: 2) { b in
            guard b.count >= 2 else { return nil }
            return Double(b[0]) * 256.0 + Double(b[1])
        },
        OBDPIDDefinition(id: 0x33, name: "Barometric Pressure", unit: "kPa") { b in
            b.first.map { Double($0) }
        },
        OBDPIDDefinition(id: 0x34, name: "Oxygen sensor 1 Wide Range Current (mA)", unit: "mA", byteLength: 4) { b in
            guard b.count >= 4 else { return nil }
            return ((Double(b[2]) * 256.0 + Double(b[3])) / 256.0) - 128.0
        },
        OBDPIDDefinition(id: 0x3C, name: "Catalyst Temp B1S1", unit: "°C", byteLength: 2) { b in
            guard b.count >= 2 else { return nil }
            return ((Double(b[0]) * 256.0 + Double(b[1])) / 10.0) - 40.0
        },
        OBDPIDDefinition(id: 0x42, name: "Control Module Voltage", unit: "V", byteLength: 2) { b in
            guard b.count >= 2 else { return nil }
            return (Double(b[0]) * 256.0 + Double(b[1])) / 1000.0
        },
        OBDPIDDefinition(id: 0x43, name: "Absolute Load Value", unit: "%", byteLength: 2) { b in
            guard b.count >= 2 else { return nil }
            return (Double(b[0]) * 256.0 + Double(b[1])) * 100.0 / 255.0
        },
        OBDPIDDefinition(id: 0x44, name: "Commanded Equivalence Ratio", unit: "λ", byteLength: 2) { b in
            guard b.count >= 2 else { return nil }
            return (Double(b[0]) * 256.0 + Double(b[1])) * 2.0 / 65536.0
        },
        OBDPIDDefinition(id: 0x45, name: "Relative Throttle Pos", unit: "%") { b in
            b.first.map { Double($0) * 100.0 / 255.0 }
        },
        OBDPIDDefinition(id: 0x46, name: "Ambient Air Temp", unit: "°C") { b in
            b.first.map { Double($0) - 40.0 }
        },
        OBDPIDDefinition(id: 0x47, name: "Absolute throttle position B", unit: "%") { b in
            b.first.map { Double($0) * 100.0 / 255.0 }
        },
        OBDPIDDefinition(id: 0x49, name: "Accelerator Pedal Pos D", unit: "%") { b in
            b.first.map { Double($0) * 100.0 / 255.0 }
        },
        OBDPIDDefinition(id: 0x4A, name: "Absolute pedal position E", unit: "%") { b in
            b.first.map { Double($0) * 100.0 / 255.0 }
        },
        OBDPIDDefinition(id: 0x4C, name: "Commanded Throttle Actuator", unit: "%") { b in
            b.first.map { Double($0) * 100.0 / 255.0 }
        },
        OBDPIDDefinition(id: 0x55, name: "Short term secondary oxygen sensor trim Bank 1", unit: "%", byteLength: 2) { b in
            b.first.map { (Double($0) - 128.0) * 100.0 / 128.0 }
        },
        OBDPIDDefinition(id: 0x56, name: "Long term secondary oxygen sensor trim Bank 1", unit: "%", byteLength: 2) { b in
            b.first.map { (Double($0) - 128.0) * 100.0 / 128.0 }
        },
        OBDPIDDefinition(id: 0x5B, name: "Hybrid Battery Pack Remaining Life", unit: "%") { b in
            b.first.map { Double($0) * 100.0 / 255.0 }
        },
        OBDPIDDefinition(id: 0x5C, name: "Engine Oil Temperature", unit: "°C") { b in
            b.first.map { Double($0) - 40.0 }
        },
        OBDPIDDefinition(id: 0x5D, name: "Fuel Injection Timing", unit: "°", byteLength: 2) { b in
            guard b.count >= 2 else { return nil }
            return (Double(b[0]) * 256 + Double(b[1])) / 128.0 - 210.0
        },
        OBDPIDDefinition(id: 0x5E, name: "Engine Fuel Rate", unit: "L/h", byteLength: 2) { b in
            guard b.count >= 2 else { return nil }
            return (Double(b[0]) * 256 + Double(b[1])) / 20.0
        },
        OBDPIDDefinition(id: 0x61, name: "Driver's Demand Engine Percent Torque", unit: "%") { b in
            b.first.map { Double($0) - 125.0 }
        },
        OBDPIDDefinition(id: 0x62, name: "Actual Engine Percent Torque", unit: "%") { b in
            b.first.map { Double($0) - 125.0 }
        },
        OBDPIDDefinition(id: 0x63, name: "Engine Reference Torque", unit: "Nm", byteLength: 2) { b in
            guard b.count >= 2 else { return nil }
            return Double(b[0]) * 256 + Double(b[1])
        }
    ]

    public static func parseSupportedBitmask(basePID: UInt8, dataBytes: [UInt8]) -> Set<UInt8> {
        guard dataBytes.count >= 4 else { return [] }
        var supported = Set<UInt8>()
        for byteIndex in 0..<4 {
            let b = dataBytes[byteIndex]
            for bit in 0..<8 {
                if (b & (1 << (7 - bit))) != 0 {
                    let pid = basePID + UInt8(byteIndex * 8 + bit + 1)
                    supported.insert(pid)
                }
            }
        }
        return supported
    }
}
