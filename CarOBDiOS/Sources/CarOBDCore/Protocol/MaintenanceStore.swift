import Foundation

public struct ServiceKitTemplate: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let badge: String
    public let intervalKm: Double
    public let intervalMonths: Int
    public let description: String
    public let subTasks: [String]
    public let iconName: String

    public static let i20NLineTemplates: [ServiceKitTemplate] = [
        ServiceKitTemplate(
            id: "kit_periodic",
            title: "Service",
            badge: "Frequent",
            intervalKm: 10000,
            intervalMonths: 12,
            description: "Oil, filters and inspection in one go.",
            subTasks: ["Oil Change", "Oil Filter", "Air Filter Replacement", "Cabin Air Filter", "General Inspection"],
            iconName: "wrench.and.screwdriver.fill"
        ),
        ServiceKitTemplate(
            id: "kit_tires",
            title: "Tire & Alignment",
            badge: "Frequent",
            intervalKm: 10000,
            intervalMonths: 6,
            description: "Rotate tires, rebalance and set pressures.",
            subTasks: ["Tire Rotation", "Wheel Balancing", "Tire Pressure Check"],
            iconName: "circle.circle"
        ),
        ServiceKitTemplate(
            id: "kit_brakes",
            title: "Brake Service",
            badge: "Popular",
            intervalKm: 30000,
            intervalMonths: 24,
            description: "Pads, discs and brake fluid inspection.",
            subTasks: ["Brake Inspection", "Brake Pad Replacement", "Brake Disc Check", "Brake Fluid Change"],
            iconName: "exclamationmark.octagon"
        ),
        ServiceKitTemplate(
            id: "kit_major",
            title: "Major Service",
            badge: "Scheduled",
            intervalKm: 40000,
            intervalMonths: 36,
            description: "Full service plus spark plugs, brake fluid and coolant.",
            subTasks: ["Oil Change", "Oil Filter", "Spark Plugs (1.0 T-GDI)", "Brake Fluid", "Coolant Flush"],
            iconName: "gearshape.2.fill"
        )
    ]
}

public struct MaintenanceItem: Codable, Identifiable, Sendable, Equatable {
    public let id: UUID
    public var title: String
    public var vehicleName: String
    public var subTasks: [String]
    public var intervalKm: Double
    public var intervalMonths: Int
    public var lastDoneOdometerKm: Double
    public var lastDoneDate: Date
    public var isCompleted: Bool
    public var completedDate: Date?
    public var completedOdometerKm: Double?
    public var cost: Double
    public var notes: String

    public init(
        id: UUID = UUID(),
        title: String,
        vehicleName: String = "Hyundai i20 N Line (BC3)",
        subTasks: [String] = [],
        intervalKm: Double = 10000,
        intervalMonths: Int = 12,
        lastDoneOdometerKm: Double = 0,
        lastDoneDate: Date = Date(),
        isCompleted: Bool = false,
        completedDate: Date? = nil,
        completedOdometerKm: Double? = nil,
        cost: Double = 0,
        notes: String = ""
    ) {
        self.id = id
        self.title = title
        self.vehicleName = vehicleName
        self.subTasks = subTasks
        self.intervalKm = intervalKm
        self.intervalMonths = intervalMonths
        self.lastDoneOdometerKm = lastDoneOdometerKm
        self.lastDoneDate = lastDoneDate
        self.isCompleted = isCompleted
        self.completedDate = completedDate
        self.completedOdometerKm = completedOdometerKm
        self.cost = cost
        self.notes = notes
    }

    public var nextDueOdometerKm: Double {
        lastDoneOdometerKm + max(0, intervalKm)
    }

    public var nextDueDate: Date {
        Calendar.current.date(byAdding: .month, value: max(1, intervalMonths), to: lastDoneDate) ?? lastDoneDate
    }

    public func remainingKm(currentOdometerKm: Double) -> Double {
        nextDueOdometerKm - currentOdometerKm
    }

    public func remainingDays(from now: Date = Date()) -> Int {
        let secs = nextDueDate.timeIntervalSince(now)
        return Int((secs / 86400.0).rounded(.down))
    }

    public func progressRatio(currentOdometerKm: Double, now: Date = Date()) -> Double {
        if intervalKm > 0 && currentOdometerKm > 0 {
            let elapsed = max(0, currentOdometerKm - lastDoneOdometerKm)
            return min(1.0, max(0.0, elapsed / intervalKm))
        }
        let totalSecs = max(86400.0, nextDueDate.timeIntervalSince(lastDoneDate))
        let elapsedSecs = max(0, now.timeIntervalSince(lastDoneDate))
        return min(1.0, max(0.0, elapsedSecs / totalSecs))
    }

    public func isOverdue(currentOdometerKm: Double, now: Date = Date()) -> Bool {
        if currentOdometerKm > 0 && remainingKm(currentOdometerKm: currentOdometerKm) <= 0 {
            return true
        }
        return remainingDays(from: now) < 0
    }
}

public enum MaintenanceStore {
    private static var defaultURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = docs.appendingPathComponent("CarOBD/Care", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("maintenance.json")
    }

    public static func defaultItems(currentOdometerKm: Double = 15000) -> [MaintenanceItem] {
        let baseKm = max(0, currentOdometerKm - 4500)
        return [
            MaintenanceItem(
                title: "Oil Change",
                subTasks: ["Engine Oil (0W-20 / 0W-30)", "Oil Filter"],
                intervalKm: 10000,
                intervalMonths: 12,
                lastDoneOdometerKm: baseKm
            ),
            MaintenanceItem(
                title: "Tire Rotation & Alignment",
                subTasks: ["Tire Rotation", "Wheel Balancing", "Tire Pressure Check"],
                intervalKm: 10000,
                intervalMonths: 6,
                lastDoneOdometerKm: baseKm
            ),
            MaintenanceItem(
                title: "Brake Pad Inspection",
                subTasks: ["Front Pads", "Rear Pads", "Brake Fluid"],
                intervalKm: 20000,
                intervalMonths: 24,
                lastDoneOdometerKm: max(0, currentOdometerKm - 8000)
            )
        ]
    }

    public static func load(from url: URL? = nil) -> [MaintenanceItem] {
        let target = url ?? defaultURL
        if let data = try? Data(contentsOf: target),
           let decoded = try? JSONDecoder().decode([MaintenanceItem].self, from: data) {
            return decoded
        }
        let seeded = defaultItems()
        save(seeded, to: target)
        return seeded
    }

    public static func save(_ items: [MaintenanceItem], to url: URL? = nil) {
        let target = url ?? defaultURL
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: target, options: .atomic)
        }
    }
}
