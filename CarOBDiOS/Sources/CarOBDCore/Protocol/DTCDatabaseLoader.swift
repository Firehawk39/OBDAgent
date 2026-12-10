import Foundation

public struct VersionedDTCDatabase: Sendable {
    public let version: String
    public let descriptions: [String: String]
}

public enum DTCDatabaseLoader {
    /// Accepts the current flat dictionary fixture and normalized row collections
    /// from recovered databases without coupling diagnostics to one source schema.
    public static func decode(_ data: Data, version: String = "unknown") -> VersionedDTCDatabase? {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return nil }
        var result: [String: String] = [:]

        if let dictionary = root as? [String: Any] {
            for (code, value) in dictionary {
                if let description = value as? String, isDTCCode(code) {
                    result[code.uppercased()] = description
                }
            }
            for key in ["dtcs", "DTCs", "items", "Items", "data", "Data"] {
                if let rows = dictionary[key] as? [[String: Any]] {
                    merge(rows: rows, into: &result)
                } else if let nested = dictionary[key] as? [String: Any] {
                    for (code, value) in nested where isDTCCode(code) {
                        if let description = value as? String { result[code.uppercased()] = description }
                        else if let row = value as? [String: Any] {
                            let description = (row["description"] ?? row["Description"] ?? row["text"] ?? row["Text"]) as? String
                            if let description { result[code.uppercased()] = description }
                        }
                    }
                }
            }
        } else if let rows = root as? [[String: Any]] {
            merge(rows: rows, into: &result)
        }

        guard !result.isEmpty else { return nil }
        return VersionedDTCDatabase(version: version, descriptions: result)
    }

    private static func merge(rows: [[String: Any]], into result: inout [String: String]) {
        for row in rows {
            let code = (row["code"] ?? row["Code"] ?? row["dtc"] ?? row["DTC"]) as? String
            let description = (row["description"] ?? row["Description"] ?? row["text"] ?? row["Text"]) as? String
            guard let code, let description, isDTCCode(code) else { continue }
            result[code.uppercased()] = description
        }
    }

    private static func isDTCCode(_ value: String) -> Bool {
        let code = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard code.count == 5 else { return false }
        let chars = Array(code)
        return "PCBU".contains(chars[0]) && chars.dropFirst().allSatisfy { $0.isHexDigit }
    }
}
