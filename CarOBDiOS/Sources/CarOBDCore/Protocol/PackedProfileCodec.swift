import Foundation

public indirect enum ProfileJSONValue: Codable, Hashable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([ProfileJSONValue])
    case object([String: ProfileJSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([ProfileJSONValue].self) { self = .array(value) }
        else { self = .object(try container.decode([String: ProfileJSONValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
}

public struct DecodedPackedProfile: Sendable {
    public let assets: [String]
    public let profileIdentifier: Int
    public let pids: [CustomPIDDefinition]
}

public enum PackedProfileCodecError: Error, LocalizedError {
    case invalidRecord
    case unsupportedVersion(String)
    case malformedPID(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidRecord: return "Packed profile record is missing required fields."
        case .unsupportedVersion(let version): return "Unsupported packed profile version: \(version)"
        case .malformedPID(let index): return "Packed profile PID at index \(index) is malformed."
        }
    }
}

/// Reader for the observed `v8:` profile shard format. The short source keys
/// are expanded before decoding so the existing, validated PID decoder remains
/// the single implementation of payload semantics.
public enum PackedProfileCodec {
    private static let fieldNames: [String: String] = [
        "CMD": "Command", "HDR": "Header", "NM": "Name", "SNM": "ShortName",
        "UN": "Units", "SBI": "SBI", "DL": "DL", "MUL": "MUL", "DIV": "DIV",
        "OFS": "OFS", "SIG": "SIG", "BIT": "BIT", "RBS": "RBS", "RL": "RL",
        "TP": "TP", "FR": "Formula", "BCM": "BCM", "ACM": "ACM", "TVV": "TVV"
    ]

    public static func decode(recordData: Data) throws -> DecodedPackedProfile {
        guard let outer = try JSONSerialization.jsonObject(with: recordData) as? [String: Any],
              let assets = outer["a"] as? [String],
              let packed = outer["p"] as? String,
              let profileIdentifier = (outer["pi"] as? NSNumber)?.intValue else {
            throw PackedProfileCodecError.invalidRecord
        }

        guard packed.hasPrefix("v8:") else {
            throw PackedProfileCodecError.unsupportedVersion(String(packed.prefix(3)))
        }
        let json = String(packed.dropFirst(3))
        guard let pidObjects = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]] else {
            throw PackedProfileCodecError.invalidRecord
        }

        let decoder = JSONDecoder()
        var definitions: [CustomPIDDefinition] = []
        definitions.reserveCapacity(pidObjects.count)
        for (index, source) in pidObjects.enumerated() {
            var expanded: [String: Any] = [:]
            for (key, value) in source {
                expanded[fieldNames[key] ?? key] = value
            }
            guard expanded["Command"] is String, expanded["Name"] is String else {
                throw PackedProfileCodecError.malformedPID(index)
            }
            do {
                let data = try JSONSerialization.data(withJSONObject: expanded)
                definitions.append(try decoder.decode(CustomPIDDefinition.self, from: data))
            } catch {
                throw PackedProfileCodecError.malformedPID(index)
            }
        }
        return DecodedPackedProfile(assets: assets, profileIdentifier: profileIdentifier, pids: definitions)
    }

    /// Decodes a shard independently so one malformed row does not discard
    /// valid profile records that share the same shard.
    public static func decodeShard(_ data: Data) -> [DecodedPackedProfile] {
        guard let rows = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return [] }
        return rows.compactMap { row in
            guard let rowData = try? JSONSerialization.data(withJSONObject: row) else { return nil }
            return try? decode(recordData: rowData)
        }
    }
}

public struct PackedProfileCatalog: Sendable {
    public let profiles: [DecodedPackedProfile]

    public init(shardData: [Data]) {
        self.profiles = shardData.flatMap(PackedProfileCodec.decodeShard)
    }

    public static func loadBundled(resourceDirectory: String = "PackedProfiles") -> PackedProfileCatalog {
        let data = (CarOBDResources.bundle.urls(forResourcesWithExtension: "json", subdirectory: resourceDirectory) ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { try? Data(contentsOf: $0) }
        return PackedProfileCatalog(shardData: data)
    }

    public func profile(identifier: Int) -> DecodedPackedProfile? {
        profiles.first { $0.profileIdentifier == identifier }
    }

    public func profile(matchingAsset asset: String) -> DecodedPackedProfile? {
        profiles.first { $0.assets.contains(asset) }
    }
}
