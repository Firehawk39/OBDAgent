import Foundation

private final class CarOBDBundleToken {}

enum CarOBDResources {
    static var bundle: Bundle {
        #if SWIFT_PACKAGE
        return .module
        #else
        return Bundle(for: CarOBDBundleToken.self)
        #endif
    }
}

public struct DiagnosticTroubleCode: Identifiable, Hashable, Sendable {
    public let code: String
    public let description: String
    public var id: String { code }
}

public enum DTCDecoder {
    private static let prefixes = ["P", "C", "B", "U"]

    public static let databaseVersion: String = {
        loadDatabase(named: "dtcdb_hyundai_kia").version
    }()

    private static let hyundaiKiaTable: [String: String] = {
        loadDatabase(named: "dtcdb_hyundai_kia").descriptions
    }()

    private static let lookupTable: [String: String] = {
        loadDatabase(named: "dtcdb_obdii").descriptions
    }()

    private static func loadDatabase(named name: String) -> VersionedDTCDatabase {
        guard let url = CarOBDResources.bundle.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let database = DTCDatabaseLoader.decode(data, version: name) else {
            return VersionedDTCDatabase(version: "unavailable", descriptions: [:])
        }
        return database
    }

    public static func description(for code: String) -> String {
        hyundaiKiaTable[code] ?? lookupTable[code] ?? "Manufacturer / generic diagnostic trouble code"
    }

    public static func decode(bytes: [UInt8]) -> [DiagnosticTroubleCode] {
        var codes: [DiagnosticTroubleCode] = []
        var i = 0
        while i + 1 < bytes.count {
            let b1 = bytes[i]
            let b2 = bytes[i + 1]
            i += 2
            if b1 == 0x00 && b2 == 0x00 { continue }
            let prefixIndex = Int((b1 >> 6) & 0x03)
            let d1 = (b1 >> 4) & 0x03
            let d2 = b1 & 0x0F
            let d3 = (b2 >> 4) & 0x0F
            let d4 = b2 & 0x0F
            let code = String(format: "%@%X%X%X%X", prefixes[prefixIndex], d1, d2, d3, d4)
            codes.append(DiagnosticTroubleCode(code: code, description: description(for: code)))
        }
        return codes
    }

    public static func decodeVIN(fromMode09Bytes bytes: [UInt8]) -> String? {
        guard let idx = bytes.firstIndex(of: 0x49), idx + 2 < bytes.count, bytes[idx + 1] == 0x02 else {
            return nil
        }
        let asciiBytes = bytes[(idx + 3)...].filter { $0 >= 0x30 && $0 <= 0x5A }
        let vin = String(bytes: asciiBytes, encoding: .ascii)
        return vin?.isEmpty == false ? vin : nil
    }
}
