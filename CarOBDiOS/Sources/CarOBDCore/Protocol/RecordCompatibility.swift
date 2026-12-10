import Foundation

public enum CarScannerRecordError: Error, LocalizedError {
    case invalidHeader
    case unsupportedVersion(UInt32)
    case truncatedHeader

    public var errorDescription: String? {
        switch self {
        case .invalidHeader: return "File does not contain a recognized Car Scanner BRC header."
        case .unsupportedVersion(let version): return "Unsupported Car Scanner BRC version \(version)."
        case .truncatedHeader: return "Car Scanner BRC header is incomplete."
        }
    }
}

public struct CarScannerRecordHeader: Sendable, Hashable {
    public let version: UInt32
    public let vin: String
    public let title: String
    public let payloadOffset: Int
}

/// Conservative BRC v2 header inspector based on the record marker and
/// length-prefixed VIN/title present in the user's CBZ backup fixtures.
/// Payload records are intentionally not interpreted until their binary field
/// layout is independently verified.
public enum CarScannerRecordInspector {
    private static let marker = Array("CARSCANNERRECORD".utf8)

    public static func inspectBRC(_ data: Data) throws -> CarScannerRecordHeader {
        guard data.count >= 21 else { throw CarScannerRecordError.truncatedHeader }
        guard Int(data[0]) == marker.count,
              Array(data[1..<(1 + marker.count)]) == marker else {
            throw CarScannerRecordError.invalidHeader
        }
        let version = readUInt32LE(data, at: 1 + marker.count)
        guard version == 2 else { throw CarScannerRecordError.unsupportedVersion(version) }

        var cursor = 1 + marker.count + 4
        let vin = try readLengthPrefixedString(data, cursor: &cursor)
        let title = try readLengthPrefixedString(data, cursor: &cursor)
        return CarScannerRecordHeader(version: version, vin: vin, title: title, payloadOffset: cursor)
    }

    public static func isZIPArchive(_ data: Data) -> Bool {
        data.count >= 4 && data[0] == 0x50 && data[1] == 0x4B
            && [UInt8(0x03), UInt8(0x05), UInt8(0x07)].contains(data[2])
    }

    private static func readLengthPrefixedString(_ data: Data, cursor: inout Int) throws -> String {
        guard cursor < data.count else { throw CarScannerRecordError.truncatedHeader }
        let length = Int(data[cursor])
        cursor += 1
        guard cursor + length <= data.count,
              let value = String(data: data[cursor..<(cursor + length)], encoding: .utf8) else {
            throw CarScannerRecordError.truncatedHeader
        }
        cursor += length
        return value
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset]) | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16) | (UInt32(data[offset + 3]) << 24)
    }
}
