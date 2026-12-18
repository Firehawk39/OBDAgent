import Foundation

// MARK: - Persistent Fuel & Distance Accumulators (Trip / 10s / Today / Week / Total)

public struct FuelDistanceBucket: Codable, Sendable, Equatable {
    public var distanceKm: Double = 0
    public var fuelLiters: Double = 0
    public var periodKey: String = ""

    public init(distanceKm: Double = 0, fuelLiters: Double = 0, periodKey: String = "") {
        self.distanceKm = distanceKm
        self.fuelLiters = fuelLiters
        self.periodKey = periodKey
    }

    public var avgKmPerLiter: Double {
        guard fuelLiters > 0.0001 else { return 0 }
        return distanceKm / fuelLiters
    }

    public func fuelCost(pricePerLiter: Double) -> Double {
        fuelLiters * max(0, pricePerLiter)
    }
}

public struct CalculatedSensorSnapshot: Sendable, Equatable {
    public var valuesByName: [String: Double] = [:]
    public var valuesByPIDId: [Int: Double] = [:]

    public init() {}
}

// MARK: - Calculated & Virtual Sensor Engine

public final class CalculatedSensorEngine {
    public var engineDisplacementLiters: Double = 0.998 // 2022 Hyundai i20 N Line 1.0 T-GDI
    public var volumetricEfficiency: Double = 0.82
    public var fuelPricePerLiter: Double = 100.0

    private var lastTimestamp: Date?
    private var lastSpeedKmh: Double?
    private var lastGPSSpeedKmh: Double?
    private var gpsDistanceKm: Double = 0
    private var rolling10SecSamples: [(time: Date, distKm: Double, fuelL: Double)] = []

    private var needsPersistence: Bool = false
    private var lastPersistAt: Date = .distantPast

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    public private(set) var tripBucket = FuelDistanceBucket()
    public private(set) var todayBucket: FuelDistanceBucket
    public private(set) var weekBucket: FuelDistanceBucket
    public private(set) var totalBucket: FuelDistanceBucket
    public private(set) var elapsedSeconds: TimeInterval = 0
    public private(set) var lastSnapshot = CalculatedSensorSnapshot()

    private let defaults: UserDefaults
    private static let todayKey = "CarOBD.Calculated.TodayBucket.v1"
    private static let weekKey = "CarOBD.Calculated.WeekBucket.v1"
    private static let totalKey = "CarOBD.Calculated.TotalBucket.v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let now = Date()
        let dayId = Self.dayKey(for: now)
        let weekId = Self.weekKey(for: now)

        if let data = defaults.data(forKey: Self.todayKey),
           let decoded = try? JSONDecoder().decode(FuelDistanceBucket.self, from: data),
           decoded.periodKey == dayId {
            self.todayBucket = decoded
        } else {
            self.todayBucket = FuelDistanceBucket(periodKey: dayId)
        }

        if let data = defaults.data(forKey: Self.weekKey),
           let decoded = try? JSONDecoder().decode(FuelDistanceBucket.self, from: data),
           decoded.periodKey == weekId {
            self.weekBucket = decoded
        } else {
            self.weekBucket = FuelDistanceBucket(periodKey: weekId)
        }

        if let data = defaults.data(forKey: Self.totalKey),
           let decoded = try? JSONDecoder().decode(FuelDistanceBucket.self, from: data) {
            self.totalBucket = decoded
        } else {
            self.totalBucket = FuelDistanceBucket(periodKey: "total")
        }
    }

    public func resetTrip() {
        tripBucket = FuelDistanceBucket()
        rolling10SecSamples.removeAll()
        elapsedSeconds = 0
        lastTimestamp = nil
        lastSpeedKmh = nil
        lastGPSSpeedKmh = nil
        gpsDistanceKm = 0
    }

    /// Computes all virtual/calculated sensors from live standard + custom PIDs.
    @discardableResult
    public func update(
        standardValues: [UInt8: Double],
        obdModuleVoltage: Double? = nil,
        speedCorrectionFactor: Double = 1.0,
        gpsSpeedKmh: Double? = nil,
        gpsAltitudeMeters: Double? = nil,
        fuelCalibrationFactor: Double = 1.0,
        customValues: [String: Double] = [:],
        at timestamp: Date = Date()
    ) -> CalculatedSensorSnapshot {
        let rawRPM = standardValues[0x0C] ?? 0
        let rpm = (rawRPM.isFinite && rawRPM >= 0 && rawRPM <= 8500) ? rawRPM : 0
        let rawSpeedVal = standardValues[0x0D] ?? 0
        let rawSpeed = (rawSpeedVal.isFinite && rawSpeedVal >= 0 && rawSpeedVal <= 250) ? rawSpeedVal : 0
        let scaledSpeed = max(0, rawSpeed * speedCorrectionFactor)
        let speedKmh = (scaledSpeed.isFinite && scaledSpeed <= 250) ? scaledSpeed : 0
        let rawMap = standardValues[0x0B] ?? 101.325
        let mapKpa = (rawMap.isFinite && rawMap >= 0 && rawMap <= 350) ? rawMap : 101.325
        let rawBaro = standardValues[0x33] ?? 101.325
        let baroKpa = (rawBaro.isFinite && rawBaro >= 50 && rawBaro <= 120) ? rawBaro : 101.325
        let rawIat = standardValues[0x0F] ?? 25.0
        let iatC = (rawIat.isFinite && rawIat >= -40 && rawIat <= 140) ? rawIat : 25.0
        let rawThrottle = standardValues[0x49] ?? 0
        let throttlePct = (rawThrottle.isFinite && rawThrottle >= 0 && rawThrottle <= 100) ? rawThrottle : 0
        let lambda = standardValues[0x44] ?? 1.0

        // 1. Calculated boost (psi) — PID_Id 237
        let boostKpa = mapKpa - baroKpa
        let boostPsi = boostKpa * 0.1450377377

        // 2. Engine RPM x1000
        let rpmX1000 = rpm / 1000.0

        // 3. Calculated instant fuel rate (L/h)
        // This engine exposes no MAF PID, so air mass is always modelled with
        // Speed-Density for the 0.998 L 3-cyl T-GDI.
        let effectiveMAF: Double
        if rpm > 100 {
            let iatKelvin = max(200.0, iatC + 273.15)
            let airDensityGramsPerLiter = (mapKpa * 28.97) / (8.31446 * iatKelvin)
            let intakeStrokesPerSec = (rpm / 60.0) / 2.0
            effectiveMAF = intakeStrokesPerSec * engineDisplacementLiters * volumetricEfficiency * airDensityGramsPerLiter
        } else {
            effectiveMAF = 0
        }

        // Deceleration fuel cut-off (DFCO) check
        let isFuelCut = (rpm > 1400 && throttlePct < 15.5 && mapKpa < 34.0)
        // Primary fuel-rate source: injector pulse width (PID 22E002 → custom
        // IDs 15950024/25/26). Falls back to Speed-Density when unavailable.
        let pulseWidthsMs = ["15950024", "15950025", "15950026"]
            .compactMap { customValues[$0] }
            .filter { $0.isFinite && $0 >= 0 }
        let fuelRateLh: Double
        if rpm > 50 && !pulseWidthsMs.isEmpty {
            let pwSumMs = pulseWidthsMs.count == 3
                ? pulseWidthsMs.reduce(0, +)
                : (pulseWidthsMs.reduce(0, +) / Double(pulseWidthsMs.count)) * 3.0
            if pwSumMs <= 0.05 {
                // DFCO: all cylinders report cut
                fuelRateLh = 0
            } else {
                // Empirically calibrated against exported_records/2026-10-09
                // 20-11-28.csv (849 RPM, 0.8192 ms × 3 cyl ≈ 0.7717 L/h).
                fuelRateLh = ((pwSumMs / 1000.0) * (rpm / 120.0) * 3600.0 * 0.01233) * fuelCalibrationFactor
            }
        } else if isFuelCut || rpm <= 50 {
            fuelRateLh = 0
        } else {
            let safeLambda = max(0.65, min(1.5, lambda))
            let gramsFuelPerSec = effectiveMAF / (14.7 * safeLambda)
            // Fuel calibration factor (user adjustable, 0.85–1.15) scales the
            // modelled fuel rate to match factory MID readings.
            fuelRateLh = ((gramsFuelPerSec / 740.0) * 3600.0) * fuelCalibrationFactor
        }

        // 4. Instant engine power (based on fuel consumption) (hp) — PID_Id 238
        // Gasoline ~9.5 kWh/L thermal energy * ~0.30 brake thermal efficiency * 1.341 hp/kW ≈ 3.82 hp per L/h
        let instantPowerHp = fuelRateLh * 3.82

        // 5. Fuel economizer (1 = economical/DFCO, 0 = normal, -1 = heavy load)
        let economizer: Double
        if isFuelCut || (speedKmh > 20 && throttlePct < 22) {
            economizer = 1.0
        } else if throttlePct > 55 || boostPsi > 4.0 {
            economizer = -1.0
        } else {
            economizer = 0.0
        }

        // 6. Instant fuel consumption (km/L) — PID_Id 230
        let instantKmPerL: Double
        if fuelRateLh > 0.05 && speedKmh > 1.0 {
            instantKmPerL = min(99.9, speedKmh / fuelRateLh)
        } else {
            instantKmPerL = 0
        }

        // 7. Delta time integration for acceleration, distance, fuel used, and rolling 10s
        var accelG = 0.0
        if let prev = lastTimestamp {
            let dt = timestamp.timeIntervalSince(prev)
            if dt > 0 && dt < 30.0 {
                elapsedSeconds += dt
                let deltaDistKm = speedKmh * (dt / 3600.0)
                let deltaFuelL = fuelRateLh * (dt / 3600.0)
                if let gpsSpeedKmh, let lastGPSSpeedKmh {
                    gpsDistanceKm += max(0, (gpsSpeedKmh + lastGPSSpeedKmh) / 2) * (dt / 3600.0)
                }

                if let prevSpd = lastSpeedKmh {
                    let dvMs = (speedKmh - prevSpd) / 3.6
                    accelG = (dvMs / dt) / 9.80665
                }

                rollPeriodBucketsIfNeeded(for: timestamp)
                tripBucket.distanceKm += deltaDistKm
                tripBucket.fuelLiters += deltaFuelL
                todayBucket.distanceKm += deltaDistKm
                todayBucket.fuelLiters += deltaFuelL
                weekBucket.distanceKm += deltaDistKm
                weekBucket.fuelLiters += deltaFuelL
                totalBucket.distanceKm += deltaDistKm
                totalBucket.fuelLiters += deltaFuelL

                rolling10SecSamples.append((timestamp, deltaDistKm, deltaFuelL))
                let cutoff = timestamp.addingTimeInterval(-10.0)
                rolling10SecSamples.removeAll { $0.time < cutoff }

                needsPersistence = true
                if timestamp.timeIntervalSince(lastPersistAt) >= 30.0 {
                    persistBuckets()
                    lastPersistAt = timestamp
                }
            }
        }
        lastTimestamp = timestamp
        lastSpeedKmh = speedKmh
        lastGPSSpeedKmh = gpsSpeedKmh

        let dist10s = rolling10SecSamples.reduce(0.0) { $0 + $1.distKm }
        let fuel10s = rolling10SecSamples.reduce(0.0) { $0 + $1.fuelL }
        let avg10sKmPerL = fuel10s > 0.00005 ? (dist10s / fuel10s) : instantKmPerL
        let avgSpeedKmh = elapsedSeconds > 1.0 ? (tripBucket.distanceKm / (elapsedSeconds / 3600.0)) : speedKmh

        var snap = CalculatedSensorSnapshot()
        let v = obdModuleVoltage ?? standardValues[0x42]

        snap.valuesByName["Calculated boost (psi)"] = boostPsi
        snap.valuesByName["Engine RPM x1000 (rpm)"] = rpmX1000
        snap.valuesByName["Calculated instant fuel rate (L/h)"] = fuelRateLh
        snap.valuesByName["Calculated instant fuel consumption (km/L)"] = instantKmPerL
        snap.valuesByName["Instant engine power (based on fuel consumption) (hp)"] = instantPowerHp
        if rpm > 50 {
            snap.valuesByName["Estimated engine torque (Nm, fuel model)"] =
                instantPowerHp * 745.699872 / (rpm * (2 * Double.pi / 60))
        }
        snap.valuesByName["Fuel economizer (based on fuel system status and throttle position) ()"] = economizer
        snap.valuesByName["Vehicle acceleration (g)"] = accelG
        snap.valuesByName["Average speed (km/h)"] = avgSpeedKmh
        if let v { snap.valuesByName["OBD Module Voltage (V)"] = v }

        snap.valuesByName["Average fuel consumption (km/L)"] = tripBucket.avgKmPerLiter
        snap.valuesByName["Average fuel consumption 10 sec (km/L)"] = avg10sKmPerL
        snap.valuesByName["Average fuel consumption (Today) (km/L)"] = todayBucket.avgKmPerLiter
        snap.valuesByName["Average fuel consumption (Week) (km/L)"] = weekBucket.avgKmPerLiter
        snap.valuesByName["Average fuel consumption (total) (km/L)"] = totalBucket.avgKmPerLiter

        snap.valuesByName["Distance travelled (km)"] = tripBucket.distanceKm
        snap.valuesByName["Distance travelled (Today) (km)"] = todayBucket.distanceKm
        snap.valuesByName["Distance travelled (Week) (km)"] = weekBucket.distanceKm
        snap.valuesByName["Distance travelled (total) (km)"] = totalBucket.distanceKm

        snap.valuesByName["Fuel used (L)"] = tripBucket.fuelLiters
        snap.valuesByName["Fuel used (Today) (L)"] = todayBucket.fuelLiters
        snap.valuesByName["Fuel used (Week) (L)"] = weekBucket.fuelLiters
        snap.valuesByName["Fuel used (total) (L)"] = totalBucket.fuelLiters

        snap.valuesByName["Fuel used price ($)"] = tripBucket.fuelCost(pricePerLiter: fuelPricePerLiter)
        snap.valuesByName["Fuel used price (Today) ($)"] = todayBucket.fuelCost(pricePerLiter: fuelPricePerLiter)
        snap.valuesByName["Fuel used price (Week) ($)"] = weekBucket.fuelCost(pricePerLiter: fuelPricePerLiter)
        snap.valuesByName["Fuel used price (total) ($)"] = totalBucket.fuelCost(pricePerLiter: fuelPricePerLiter)
        if let gpsSpeedKmh { snap.valuesByName["GPS speed (km/h)"] = max(0, gpsSpeedKmh) }
        if let gpsAltitudeMeters { snap.valuesByName["GPS altitude (m)"] = gpsAltitudeMeters }
        snap.valuesByName["GPS distance (km)"] = gpsDistanceKm

        // Map virtual PID_Id (used by dashboard.json)
        if let ect = standardValues[0x05] { snap.valuesByPIDId[5] = ect }
        snap.valuesByPIDId[12] = rpm
        snap.valuesByPIDId[13] = speedKmh
        snap.valuesByPIDId[15] = iatC
        snap.valuesByPIDId[230] = instantKmPerL
        snap.valuesByPIDId[231] = tripBucket.avgKmPerLiter
        snap.valuesByPIDId[232] = avg10sKmPerL
        snap.valuesByPIDId[233] = todayBucket.avgKmPerLiter
        snap.valuesByPIDId[234] = weekBucket.avgKmPerLiter
        snap.valuesByPIDId[235] = totalBucket.avgKmPerLiter
        snap.valuesByPIDId[237] = boostPsi
        snap.valuesByPIDId[238] = instantPowerHp

        lastSnapshot = snap
        return snap
    }

    private func rollPeriodBucketsIfNeeded(for date: Date) {
        let dayId = Self.dayKey(for: date)
        if todayBucket.periodKey != dayId {
            todayBucket = FuelDistanceBucket(periodKey: dayId)
        }
        let weekId = Self.weekKey(for: date)
        if weekBucket.periodKey != weekId {
            weekBucket = FuelDistanceBucket(periodKey: weekId)
        }
    }

    /// Forces buckets to disk immediately (e.g. on app backgrounding or trip end).
    public func flushPersistence() {
        if needsPersistence {
            persistBuckets()
            lastPersistAt = Date()
        }
    }

    private func persistBuckets() {
        let enc = JSONEncoder()
        if let d = try? enc.encode(todayBucket) { defaults.set(d, forKey: Self.todayKey) }
        if let d = try? enc.encode(weekBucket) { defaults.set(d, forKey: Self.weekKey) }
        if let d = try? enc.encode(totalBucket) { defaults.set(d, forKey: Self.totalKey) }
        needsPersistence = false
    }

    private static func dayKey(for date: Date) -> String {
        dayFormatter.string(from: date)
    }

    private static func weekKey(for date: Date) -> String {
        let cal = Calendar(identifier: .gregorian)
        let comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return String(format: "%04d-W%02d", comps.yearForWeekOfYear ?? 2026, comps.weekOfYear ?? 1)
    }
}

// MARK: - Telemetry CSV Import & Export Codec

public struct ImportedTelemetryLog: Identifiable, Sendable {
    public let id = UUID()
    public let filename: String
    public let columns: [String]
    public let samples: [TelemetrySample]

    public var durationSeconds: TimeInterval {
        guard let first = samples.first?.timestamp, let last = samples.last?.timestamp else { return 0 }
        return max(0, last.timeIntervalSince(first))
    }

    public func stats(for column: String) -> (min: Double, max: Double, avg: Double, count: Int)? {
        let vals = samples.compactMap { $0.values[column] }
        guard !vals.isEmpty else { return nil }
        let minV = vals.min() ?? 0
        let maxV = vals.max() ?? 0
        let avgV = vals.reduce(0, +) / Double(vals.count)
        return (minV, maxV, avgV, vals.count)
    }
}

public enum TelemetryCSVCodec {
    /// Exports samples in standard telemetry CSV format (`time` as `HH:mm:ss.SSS`, `"Name (unit)"` columns).
    public static func exportTelemetryCSV(samples: [TelemetrySample], columns: [String]? = nil) -> String {
        let cols: [String]
        if let provided = columns, !provided.isEmpty {
            cols = provided
        } else {
            cols = Array(Set(samples.flatMap { $0.values.keys })).sorted()
        }

        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "HH:mm:ss.SSS"

        var lines: [String] = []
        let header = (["time"] + cols.map { escapeCSV($0) }).joined(separator: ",")
        lines.append(header)

        for sample in samples {
            let ts = fmt.string(from: sample.timestamp)
            let row = [ts] + cols.map { key in
                if let val = sample.values[key] {
                    return String(val)
                }
                return ""
            }
            lines.append(row.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Parses a telemetry `.csv` file into `ImportedTelemetryLog`.
    public static func parse(csvText: String, filename: String = "imported.csv", baseDate: Date = Date()) -> ImportedTelemetryLog? {
        let cleaned = csvText.replacingOccurrences(of: "\u{FEFF}", with: "")
        let rawLines = cleaned.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let headerLine = rawLines.first else { return nil }

        let headers = parseCSVLine(headerLine).map { $0.trimmingCharacters(in: .whitespaces) }
        guard headers.count >= 2 else { return nil }

        let timeColIdx = headers.firstIndex { $0.caseInsensitiveCompare("time") == .orderedSame || $0.caseInsensitiveCompare("Timestamp") == .orderedSame } ?? 0
        let sensorIndices = headers.indices.filter { $0 != timeColIdx && !headers[$0].isEmpty }
        let sensorColumns = sensorIndices.map { headers[$0] }

        let timeFmt = DateFormatter()
        timeFmt.calendar = Calendar(identifier: .gregorian)
        timeFmt.locale = Locale(identifier: "en_US_POSIX")
        timeFmt.dateFormat = "HH:mm:ss.SSS"

        let isoFmt = ISO8601DateFormatter()
        isoFmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        let cal = Calendar(identifier: .gregorian)
        let baseComps = cal.dateComponents([.year, .month, .day], from: baseDate)

        var samples: [TelemetrySample] = []
        samples.reserveCapacity(max(0, rawLines.count - 1))

        for line in rawLines.dropFirst() {
            let cells = parseCSVLine(line)
            guard timeColIdx < cells.count else { continue }
            let rawTime = cells[timeColIdx].trimmingCharacters(in: .whitespaces)

            let parsedDate: Date
            if let iso = isoFmt.date(from: rawTime) {
                parsedDate = iso
            } else if let tod = timeFmt.date(from: rawTime) {
                let todComps = cal.dateComponents([.hour, .minute, .second, .nanosecond], from: tod)
                var merged = baseComps
                merged.hour = todComps.hour
                merged.minute = todComps.minute
                merged.second = todComps.second
                merged.nanosecond = todComps.nanosecond
                parsedDate = cal.date(from: merged) ?? baseDate
            } else {
                continue
            }

            var values: [String: Double] = [:]
            for idx in sensorIndices where idx < cells.count {
                let cell = cells[idx].trimmingCharacters(in: .whitespaces)
                if !cell.isEmpty, let num = Double(cell) {
                    values[headers[idx]] = num
                }
            }
            if !values.isEmpty {
                samples.append(TelemetrySample(timestamp: parsedDate, values: values))
            }
        }

        return ImportedTelemetryLog(filename: filename, columns: sensorColumns, samples: samples)
    }

    private static func escapeCSV(_ s: String) -> String {
        if s.contains(",") || s.contains("\"") {
            return "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return s
    }

    private static func parseCSVLine(_ line: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        var iterator = line.makeIterator()
        while let ch = iterator.next() {
            if ch == "\"" {
                inQuotes.toggle()
            } else if ch == "," && !inQuotes {
                result.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        result.append(current)
        return result
    }
}

// MARK: - Dashboard Layout JSON Importer

public struct ImportedDashboardPage: Codable, Sendable {
    public let Title: String?
    public let DashboardType: Int?
    public let Items: [ImportedDashboardItem]
}

public struct ImportedDashboardItem: Codable, Sendable {
    public let ItemType: Int?
    public let Maximum: Double?
    public let Minimum: Double?
    public let PID_Id: Int?
    public let CustomName: String?
    public let GaugeShowRedLine: Bool?
    public let GaugeRedLineStart: Double?
    public let PositionX: Double?
    public let PositionY: Double?
    public let DesiredWidth: Double?
    public let DesiredHeight: Double?
}

public struct ImportedDashboardResult: Sendable {
    public let pagesCount: Int
    public let widgetsCount: Int
    public let pageTitles: [String]

    public init(pagesCount: Int, widgetsCount: Int, pageTitles: [String]) {
        self.pagesCount = pagesCount
        self.widgetsCount = widgetsCount
        self.pageTitles = pageTitles
    }
}

public enum DashboardLayoutImporter {
    public static func mapPIDId(_ pidId: Int) -> (key: String, isStandard: Bool, defaultTitle: String, unit: String) {
        switch pidId {
        case 5: return ("05", true, "Coolant Temp", "°C")
        case 12: return ("0C", true, "Engine RPM", "rpm")
        case 13: return ("0D", true, "Vehicle Speed", "km/h")
        case 15: return ("0F", true, "Intake Air Temp", "°C")
        case 230: return ("CALC_230", false, "Instant Fuel", "km/L")
        case 231: return ("CALC_231", false, "Avg Fuel (Trip)", "km/L")
        case 232: return ("CALC_232", false, "Avg Fuel (10s)", "km/L")
        case 233: return ("CALC_233", false, "Avg Fuel (Today)", "km/L")
        case 234: return ("CALC_234", false, "Avg Fuel (Week)", "km/L")
        case 235: return ("CALC_235", false, "Avg Fuel (Total)", "km/L")
        case 237: return ("CALC_237", false, "Calculated Boost", "psi")
        case 238: return ("CALC_238", false, "Power (Fuel)", "hp")
        default:
            if pidId > 0 && pidId < 256 {
                return (String(format: "%02X", pidId), true, "PID \(String(format: "%02X", pidId))", "")
            }
            return ("\(pidId)", false, "PID \(pidId)", "")
        }
    }

    public static func decodePages(from data: Data) throws -> [ImportedDashboardPage] {
        try JSONDecoder().decode([ImportedDashboardPage].self, from: data)
    }
}
