import Foundation

public struct TripRoutePoint: Codable, Sendable, Equatable {
    public let latitude: Double
    public let longitude: Double
    public let speedKmh: Double
    public let altitudeMeters: Double?
    public let timestamp: Date

    public init(
        latitude: Double,
        longitude: Double,
        speedKmh: Double,
        altitudeMeters: Double? = nil,
        timestamp: Date = Date()
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.speedKmh = speedKmh
        self.altitudeMeters = altitudeMeters
        self.timestamp = timestamp
    }
}

public struct TripTelemetryPoint: Codable, Sendable, Equatable {
    public let timeOffsetSec: Double
    public let speedKmh: Double
    public let rpm: Double
    public let throttlePct: Double
    public let coolantC: Double

    public init(
        timeOffsetSec: Double,
        speedKmh: Double,
        rpm: Double,
        throttlePct: Double = 0,
        coolantC: Double = 0
    ) {
        self.timeOffsetSec = timeOffsetSec
        self.speedKmh = speedKmh
        self.rpm = rpm
        self.throttlePct = throttlePct
        self.coolantC = coolantC
    }
}

public struct TripRecord: Codable, Identifiable, Sendable, Equatable {
    public let id: UUID
    public let startTime: Date
    public let endTime: Date
    public let startPlace: String
    public let endPlace: String
    public let distanceKm: Double
    public let maxSpeedKmh: Double
    public let avgSpeedKmh: Double
    public let drivingSeconds: TimeInterval
    public let idleSeconds: TimeInterval
    public let stopsCount: Int
    public let fuelUsedLiters: Double
    public let fuelCost: Double
    public let maxRPM: Double
    public let maxBoostPsi: Double
    public let maxCoolantC: Double
    public let maxOilTempC: Double
    public let elevationGainMeters: Double
    public let harshBrakingCount: Int
    public let rapidAccelCount: Int
    public let routePoints: [TripRoutePoint]
    public let telemetryPoints: [TripTelemetryPoint]

    public init(
        id: UUID = UUID(),
        startTime: Date,
        endTime: Date,
        startPlace: String,
        endPlace: String,
        distanceKm: Double,
        maxSpeedKmh: Double,
        avgSpeedKmh: Double,
        drivingSeconds: TimeInterval,
        idleSeconds: TimeInterval,
        stopsCount: Int,
        fuelUsedLiters: Double,
        fuelCost: Double,
        maxRPM: Double,
        maxBoostPsi: Double,
        maxCoolantC: Double,
        maxOilTempC: Double,
        elevationGainMeters: Double,
        harshBrakingCount: Int,
        rapidAccelCount: Int,
        routePoints: [TripRoutePoint],
        telemetryPoints: [TripTelemetryPoint] = []
    ) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.startPlace = startPlace
        self.endPlace = endPlace
        self.distanceKm = distanceKm
        self.maxSpeedKmh = maxSpeedKmh
        self.avgSpeedKmh = avgSpeedKmh
        self.drivingSeconds = drivingSeconds
        self.idleSeconds = idleSeconds
        self.stopsCount = stopsCount
        self.fuelUsedLiters = fuelUsedLiters
        self.fuelCost = fuelCost
        self.maxRPM = maxRPM
        self.maxBoostPsi = maxBoostPsi
        self.maxCoolantC = maxCoolantC
        self.maxOilTempC = maxOilTempC
        self.elevationGainMeters = elevationGainMeters
        self.harshBrakingCount = harshBrakingCount
        self.rapidAccelCount = rapidAccelCount
        self.routePoints = routePoints
        self.telemetryPoints = telemetryPoints
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        startTime = try c.decode(Date.self, forKey: .startTime)
        endTime = try c.decode(Date.self, forKey: .endTime)
        startPlace = try c.decode(String.self, forKey: .startPlace)
        endPlace = try c.decode(String.self, forKey: .endPlace)
        distanceKm = try c.decode(Double.self, forKey: .distanceKm)
        maxSpeedKmh = try c.decode(Double.self, forKey: .maxSpeedKmh)
        avgSpeedKmh = try c.decode(Double.self, forKey: .avgSpeedKmh)
        drivingSeconds = try c.decode(TimeInterval.self, forKey: .drivingSeconds)
        idleSeconds = try c.decode(TimeInterval.self, forKey: .idleSeconds)
        stopsCount = try c.decode(Int.self, forKey: .stopsCount)
        fuelUsedLiters = try c.decode(Double.self, forKey: .fuelUsedLiters)
        fuelCost = try c.decode(Double.self, forKey: .fuelCost)
        maxRPM = try c.decode(Double.self, forKey: .maxRPM)
        maxBoostPsi = try c.decode(Double.self, forKey: .maxBoostPsi)
        maxCoolantC = try c.decode(Double.self, forKey: .maxCoolantC)
        maxOilTempC = try c.decode(Double.self, forKey: .maxOilTempC)
        elevationGainMeters = try c.decode(Double.self, forKey: .elevationGainMeters)
        harshBrakingCount = try c.decode(Int.self, forKey: .harshBrakingCount)
        rapidAccelCount = try c.decode(Int.self, forKey: .rapidAccelCount)
        routePoints = try c.decodeIfPresent([TripRoutePoint].self, forKey: .routePoints) ?? []
        telemetryPoints = try c.decodeIfPresent([TripTelemetryPoint].self, forKey: .telemetryPoints) ?? []
    }

    public var durationSeconds: TimeInterval {
        max(0, endTime.timeIntervalSince(startTime))
    }

    public var avgKmPerLiter: Double {
        guard fuelUsedLiters > 0.001 else { return 0 }
        return distanceKm / fuelUsedLiters
    }

    public var avgLPer100Km: Double {
        guard distanceKm > 0.05 else { return 0 }
        return (fuelUsedLiters / distanceKm) * 100.0
    }
}

/// Tracks a live Point A -> Point B trip using both OBD-II telemetry and iPhone GPS.
public struct ActiveTripTracker: Sendable {
    public private(set) var isActive: Bool = false
    public private(set) var startTime: Date?
    public private(set) var lastUpdate: Date?
    public private(set) var startPlace: String = "Point A"
    public private(set) var endPlace: String = "Point B"

    public private(set) var distanceKm: Double = 0
    public private(set) var maxSpeedKmh: Double = 0
    public private(set) var drivingSeconds: TimeInterval = 0
    public private(set) var idleSeconds: TimeInterval = 0
    public private(set) var stopsCount: Int = 0
    public private(set) var fuelUsedLiters: Double = 0
    public private(set) var maxRPM: Double = 0
    public private(set) var maxBoostPsi: Double = 0
    public private(set) var maxCoolantC: Double = 0
    public private(set) var maxOilTempC: Double = 0
    public private(set) var elevationGainMeters: Double = 0
    public private(set) var harshBrakingCount: Int = 0
    public private(set) var rapidAccelCount: Int = 0
    public private(set) var routePoints: [TripRoutePoint] = []
    public private(set) var telemetryPoints: [TripTelemetryPoint] = []

    private var wasMoving: Bool = false
    private var stoppedSince: Date?
    private var stopCountedForCurrentHalt: Bool = false
    private var lastAltitude: Double?
    private var lastSpeedKmh: Double?
    private var lastHarshEventTime: Date?
    private var lastRouteLat: Double?
    private var lastRouteLon: Double?
    private var lastTelemetrySampleTime: Date?

    public init() {}

    public mutating func start(at timestamp: Date = Date(), startPlace: String = "Point A") {
        self = ActiveTripTracker()
        self.isActive = true
        self.startTime = timestamp
        self.lastUpdate = timestamp
        self.startPlace = startPlace
    }

    public mutating func setPlaces(start: String? = nil, end: String? = nil) {
        if let s = start, !s.isEmpty { startPlace = s }
        if let e = end, !e.isEmpty { endPlace = e }
    }

    public mutating func update(
        obdSpeedKmh: Double?,
        gpsSpeedKmh: Double?,
        rpm: Double?,
        fuelRateLh: Double?,
        boostPsi: Double?,
        coolantC: Double?,
        oilTempC: Double?,
        latitude: Double?,
        longitude: Double?,
        altitudeMeters: Double?,
        throttlePct: Double? = nil,
        at timestamp: Date = Date()
    ) {
        guard isActive else { return }
        let speed = max(0, obdSpeedKmh ?? gpsSpeedKmh ?? 0)
        maxSpeedKmh = max(maxSpeedKmh, speed)
        if let r = rpm { maxRPM = max(maxRPM, r) }
        if let b = boostPsi { maxBoostPsi = max(maxBoostPsi, b) }
        if let c = coolantC { maxCoolantC = max(maxCoolantC, c) }
        if let o = oilTempC { maxOilTempC = max(maxOilTempC, o) }

        if let alt = altitudeMeters {
            if let prevAlt = lastAltitude, alt > prevAlt && (alt - prevAlt) < 50.0 {
                elevationGainMeters += (alt - prevAlt)
            }
            lastAltitude = alt
        }

        if let prev = lastUpdate {
            let dt = timestamp.timeIntervalSince(prev)
            if dt > 0 && dt < 30.0 {
                distanceKm += speed * (dt / 3600.0)
                if let rate = fuelRateLh, rate >= 0 {
                    fuelUsedLiters += rate * (dt / 3600.0)
                }

                if speed >= 2.0 {
                    drivingSeconds += dt
                    wasMoving = true
                    stoppedSince = nil
                    stopCountedForCurrentHalt = false
                } else {
                    if (rpm ?? 0) > 300 || speed < 2.0 {
                        idleSeconds += dt
                    }
                    if wasMoving {
                        if stoppedSince == nil {
                            stoppedSince = timestamp
                        } else if !stopCountedForCurrentHalt,
                                  let haltedAt = stoppedSince,
                                  timestamp.timeIntervalSince(haltedAt) >= 3.0 {
                            stopsCount += 1
                            stopCountedForCurrentHalt = true
                            wasMoving = false
                        }
                    }
                }

                if let prevSpd = lastSpeedKmh {
                    let accelG = ((speed - prevSpd) / 3.6 / dt) / 9.80665
                    let cooldownOK = lastHarshEventTime.map { timestamp.timeIntervalSince($0) >= 3.0 } ?? true
                    if cooldownOK {
                        if accelG >= 0.35 {
                            rapidAccelCount += 1
                            lastHarshEventTime = timestamp
                        } else if accelG <= -0.35 {
                            harshBrakingCount += 1
                            lastHarshEventTime = timestamp
                        }
                    }
                }
            }
        }

        if let lat = latitude, let lon = longitude {
            let movedEnough: Bool
            if let pLat = lastRouteLat, let pLon = lastRouteLon {
                movedEnough = abs(lat - pLat) > 0.00004 || abs(lon - pLon) > 0.00004
            } else {
                movedEnough = true
            }
            if movedEnough {
                routePoints.append(TripRoutePoint(
                    latitude: lat,
                    longitude: lon,
                    speedKmh: speed,
                    altitudeMeters: altitudeMeters,
                    timestamp: timestamp
                ))
                lastRouteLat = lat
                lastRouteLon = lon
            }
        }

        if let start = startTime {
            let shouldSample = lastTelemetrySampleTime.map { timestamp.timeIntervalSince($0) >= 2.0 } ?? true
            if shouldSample && telemetryPoints.count < 1800 {
                telemetryPoints.append(TripTelemetryPoint(
                    timeOffsetSec: max(0, timestamp.timeIntervalSince(start)),
                    speedKmh: speed,
                    rpm: rpm ?? 0,
                    throttlePct: throttlePct ?? 0,
                    coolantC: coolantC ?? 0
                ))
                lastTelemetrySampleTime = timestamp
            }
        }

        lastSpeedKmh = speed
        lastUpdate = timestamp
    }

    public mutating func finish(
        at timestamp: Date = Date(),
        fuelPricePerLiter: Double = 100.0,
        endPlace: String? = nil
    ) -> TripRecord? {
        guard isActive, let start = startTime else { return nil }
        isActive = false
        if let e = endPlace, !e.isEmpty { self.endPlace = e }
        let totalSecs = max(1.0, timestamp.timeIntervalSince(start))
        let avgSpd = distanceKm / (totalSecs / 3600.0)
        return TripRecord(
            id: UUID(),
            startTime: start,
            endTime: timestamp,
            startPlace: startPlace,
            endPlace: self.endPlace,
            distanceKm: distanceKm,
            maxSpeedKmh: maxSpeedKmh,
            avgSpeedKmh: avgSpd,
            drivingSeconds: drivingSeconds,
            idleSeconds: idleSeconds,
            stopsCount: stopsCount,
            fuelUsedLiters: fuelUsedLiters,
            fuelCost: fuelUsedLiters * max(0, fuelPricePerLiter),
            maxRPM: maxRPM,
            maxBoostPsi: maxBoostPsi,
            maxCoolantC: maxCoolantC,
            maxOilTempC: maxOilTempC,
            elevationGainMeters: elevationGainMeters,
            harshBrakingCount: harshBrakingCount,
            rapidAccelCount: rapidAccelCount,
            routePoints: routePoints,
            telemetryPoints: telemetryPoints
        )
    }
}

public enum TripLogbookStore {
    private static var storeURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = docs.appendingPathComponent("CarOBD/Trips", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("trips.json")
    }

    public static func load() -> [TripRecord] {
        guard let data = try? Data(contentsOf: storeURL),
              let decoded = try? JSONDecoder().decode([TripRecord].self, from: data) else {
            return []
        }
        return decoded
    }

    public static func save(_ trips: [TripRecord]) {
        if let data = try? JSONEncoder().encode(trips) {
            try? data.write(to: storeURL, options: .atomic)
        }
    }

    public static func append(_ trip: TripRecord) -> [TripRecord] {
        var all = load()
        all.insert(trip, at: 0)
        if all.count > 200 {
            all = Array(all.prefix(200))
        }
        save(all)
        return all
    }
}
