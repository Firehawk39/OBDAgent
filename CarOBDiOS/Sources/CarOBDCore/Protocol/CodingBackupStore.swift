import Foundation

public struct CodingBackupRecord: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let routineId: String
    public let routineName: String
    public let ecuHeader: String
    public let openSession: String
    public let preWrite: String
    public let readCommand: String
    public let writePrefix: String
    public let originalHex: String
    public let writtenHex: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        routineId: String,
        routineName: String,
        ecuHeader: String,
        openSession: String,
        preWrite: String,
        readCommand: String,
        writePrefix: String,
        originalHex: String,
        writtenHex: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.routineId = routineId
        self.routineName = routineName
        self.ecuHeader = ecuHeader
        self.openSession = openSession
        self.preWrite = preWrite
        self.readCommand = readCommand
        self.writePrefix = writePrefix
        self.originalHex = originalHex
        self.writtenHex = writtenHex
    }
}

public enum CodingBackupStore {
    public static func defaultFileURL() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = docs.appendingPathComponent("CarOBD", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("coding_backups.json")
    }

    public static func load(fileURL: URL = defaultFileURL()) -> [CodingBackupRecord] {
        guard let data = try? Data(contentsOf: fileURL),
              let records = try? JSONDecoder().decode([CodingBackupRecord].self, from: data) else {
            return []
        }
        return records.sorted { $0.timestamp > $1.timestamp }
    }

    public static func append(_ record: CodingBackupRecord, fileURL: URL = defaultFileURL()) {
        var existing = load(fileURL: fileURL)
        existing.insert(record, at: 0)
        if let data = try? JSONEncoder().encode(existing) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    public static func delete(id: UUID, fileURL: URL = defaultFileURL()) {
        let filtered = load(fileURL: fileURL).filter { $0.id != id }
        if let data = try? JSONEncoder().encode(filtered) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    public static func exportJSON(fileURL: URL = defaultFileURL()) -> Data? {
        let records = load(fileURL: fileURL)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(records)
    }

    /// Restores a previously backed-up original ECU hex payload using `HyundaiKiaServiceEngine`.
    public static func restore(_ record: CodingBackupRecord, session: ELM327Session) async -> ServiceExecutionResult {
        let restoreRoutine = ServiceRoutine(
            id: "restore_\(record.id.uuidString)",
            category: "Backup Restore",
            name: "Restore \(record.routineName)",
            description: "Restoring original ECU coding",
            notes: "",
            requestHeader: record.ecuHeader,
            responseHeader: CAN11bitHelper.expectedResponseHeaders(forRequestHeader: record.ecuHeader).first ?? "",
            openSession: record.openSession,
            closeSession: "1001",
            readCommand: record.readCommand,
            writePrefix: record.writePrefix,
            preRead: "",
            preWrite: record.preWrite,
            postWrite: "3E00",
            timingATST: "96",
            hasCurrentState: false,
            valueType: 2,
            multiChangeID: false,
            sbi: 0, dl: 1, mul: 1, ofs: 0, sig: false, rbs: false,
            options: []
        )
        return await HyundaiKiaServiceEngine.execute(
            routine: restoreRoutine,
            option: nil,
            customValueHex: record.originalHex,
            session: session
        )
    }
}
