import Foundation

public struct FuelFillUpRecord: Codable, Identifiable, Sendable, Equatable {
    public let id: UUID
    public let date: Date
    public let odometerKm: Double
    public let liters: Double
    public let pricePerLiter: Double
    public let isFullTank: Bool
    public let stationNote: String

    public init(
        id: UUID = UUID(),
        date: Date = Date(),
        odometerKm: Double,
        liters: Double,
        pricePerLiter: Double,
        isFullTank: Bool = true,
        stationNote: String = ""
    ) {
        self.id = id
        self.date = date
        self.odometerKm = odometerKm
        self.liters = liters
        self.pricePerLiter = pricePerLiter
        self.isFullTank = isFullTank
        self.stationNote = stationNote
    }

    public var totalCost: Double {
        max(0, liters) * max(0, pricePerLiter)
    }
}

public struct FuelSummaryStats: Sendable, Equatable {
    public let totalLiters: Double
    public let totalCost: Double
    public let totalDistanceKm: Double
    public let avgKmPerLiter: Double
    public let avgLPer100Km: Double
    public let costPerKm: Double
}

public enum FuelLogStore {
    private static var defaultURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = docs.appendingPathComponent("CarOBD/Fuel", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("fuel_logs.json")
    }

    public static func load(from url: URL? = nil) -> [FuelFillUpRecord] {
        let target = url ?? defaultURL
        guard let data = try? Data(contentsOf: target),
              let decoded = try? JSONDecoder().decode([FuelFillUpRecord].self, from: data) else {
            return []
        }
        return decoded.sorted { $0.odometerKm > $1.odometerKm }
    }

    public static func save(_ records: [FuelFillUpRecord], to url: URL? = nil) {
        let target = url ?? defaultURL
        if let data = try? JSONEncoder().encode(records) {
            try? data.write(to: target, options: .atomic)
        }
    }

    public static func append(_ record: FuelFillUpRecord, to url: URL? = nil) -> [FuelFillUpRecord] {
        var all = load(from: url)
        all.insert(record, at: 0)
        all.sort { $0.odometerKm > $1.odometerKm }
        save(all, to: url)
        return all
    }

    public static func delete(id: UUID, from url: URL? = nil) -> [FuelFillUpRecord] {
        var all = load(from: url)
        all.removeAll { $0.id == id }
        save(all, to: url)
        return all
    }

    /// Computes tank-to-tank efficiency across sorted fill-ups (ascending odometer).
    public static func computeStats(for records: [FuelFillUpRecord]) -> FuelSummaryStats {
        let sorted = records.sorted { $0.odometerKm < $1.odometerKm }
        let totalL = sorted.reduce(0.0) { $0 + max(0, $1.liters) }
        let totalCost = sorted.reduce(0.0) { $0 + $1.totalCost }
        guard sorted.count >= 2,
              let first = sorted.first,
              let last = sorted.last,
              last.odometerKm > first.odometerKm else {
            return FuelSummaryStats(
                totalLiters: totalL,
                totalCost: totalCost,
                totalDistanceKm: 0,
                avgKmPerLiter: 0,
                avgLPer100Km: 0,
                costPerKm: 0
            )
        }
        let dist = last.odometerKm - first.odometerKm
        let consumedBetween = sorted.dropFirst().reduce(0.0) { $0 + max(0, $1.liters) }
        let costBetween = sorted.dropFirst().reduce(0.0) { $0 + $1.totalCost }
        let kmPerL = consumedBetween > 0.01 ? (dist / consumedBetween) : 0
        let lPer100 = dist > 0.1 ? (consumedBetween / dist) * 100.0 : 0
        let costPerKm = dist > 0.1 ? (costBetween / dist) : 0
        return FuelSummaryStats(
            totalLiters: totalL,
            totalCost: totalCost,
            totalDistanceKm: dist,
            avgKmPerLiter: kmPerL,
            avgLPer100Km: lPer100,
            costPerKm: costPerKm
        )
    }
}
