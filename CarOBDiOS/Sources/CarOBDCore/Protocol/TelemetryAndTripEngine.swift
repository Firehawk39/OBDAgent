import Foundation

public struct TelemetrySample: Codable, Sendable {
    public let timestamp: Date
    public let values: [String: Double]
    public let latitude: Double?
    public let longitude: Double?
    public let altitudeMeters: Double?
    public let gpsSpeedKmh: Double?

    public init(
        timestamp: Date = Date(),
        values: [String: Double],
        latitude: Double? = nil,
        longitude: Double? = nil,
        altitudeMeters: Double? = nil,
        gpsSpeedKmh: Double? = nil
    ) {
        self.timestamp = timestamp
        self.values = values
        self.latitude = latitude
        self.longitude = longitude
        self.altitudeMeters = altitudeMeters
        self.gpsSpeedKmh = gpsSpeedKmh
    }
}

public final class TelemetryRecorder {
    public private(set) var isRecording: Bool = false
    public private(set) var samples: [TelemetrySample] = []
    public private(set) var columnOrder: [String] = []
    
    /// Max samples kept in memory to prevent runaway RAM usage on long drives.
    /// At 7 Hz, 5000 samples is ~12 minutes.
    private let maxMemorySamples = 5000

    public init() {}

    public func start() {
        samples.removeAll()
        columnOrder.removeAll()
        isRecording = true
    }

    public func stop() {
        isRecording = false
    }

    public func record(
        values: [String: Double],
        latitude: Double? = nil,
        longitude: Double? = nil,
        altitudeMeters: Double? = nil,
        gpsSpeedKmh: Double? = nil,
        at timestamp: Date = Date()
    ) {
        guard isRecording, !values.isEmpty || (latitude != nil && longitude != nil) else { return }
        
        // Track unique columns for CSV header
        if columnOrder.count < 100 { // Safety limit on columns
            let newColumns = values.keys.filter { !columnOrder.contains($0) }.sorted()
            columnOrder.append(contentsOf: newColumns)
        }
        
        samples.append(TelemetrySample(
            timestamp: timestamp,
            values: values,
            latitude: latitude,
            longitude: longitude,
            altitudeMeters: altitudeMeters,
            gpsSpeedKmh: gpsSpeedKmh
        ))
        
        if samples.count > maxMemorySamples {
            // In a full implementation, we would append to a file here.
            // For the SE optimization, we cap memory first.
            samples.removeFirst(samples.count - maxMemorySamples)
        }
    }

    public var routePoints: [(lat: Double, lon: Double, speedKmh: Double)] {
        samples.compactMap { s in
            guard let lat = s.latitude, let lon = s.longitude else { return nil }
            let spd = s.gpsSpeedKmh ?? s.values["010D"] ?? 0
            return (lat, lon, spd)
        }
    }

    public func exportCSV(columns: [String]? = nil) -> String {
        let cols: [String]
        if let provided = columns, !provided.isEmpty {
            cols = provided
        } else {
            let recordedColumns = Array(Set(samples.flatMap { $0.values.keys }))
            cols = columnOrder.isEmpty ? recordedColumns.sorted() : columnOrder
        }
        let hasGPS = samples.contains { $0.latitude != nil && $0.longitude != nil }
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        var lines: [String] = []
        let gpsHeaders = hasGPS ? ["Latitude", "Longitude", "Altitude_m", "GPS_Speed_kmh"] : []
        let header = (["Timestamp"] + gpsHeaders + cols.map { escapeCSV($0) }).joined(separator: ",")
        lines.append(header)

        for sample in samples {
            let ts = fmt.string(from: sample.timestamp)
            let gpsCells: [String] = hasGPS ? [
                sample.latitude.map { String(format: "%.6f", $0) } ?? "",
                sample.longitude.map { String(format: "%.6f", $0) } ?? "",
                sample.altitudeMeters.map { String(format: "%.1f", $0) } ?? "",
                sample.gpsSpeedKmh.map { String(format: "%.1f", $0) } ?? "",
            ] : []
            let row = [ts] + gpsCells + cols.map { key in
                if let val = sample.values[key] {
                    return String(format: "%.3f", val)
                }
                return ""
            }
            lines.append(row.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public func exportGPX(trackName: String = "CarOBD Drive Log") -> String {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var out = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="CarOBD" xmlns="http://www.topografix.com/GPX/1/1">
          <trk>
            <name>\(escapeXML(trackName))</name>
            <trkseg>
        """
        for s in samples {
            guard let lat = s.latitude, let lon = s.longitude else { continue }
            out += "\n      <trkpt lat=\"\(String(format: "%.6f", lat))\" lon=\"\(String(format: "%.6f", lon))\">"
            if let ele = s.altitudeMeters {
                out += "\n        <ele>\(String(format: "%.1f", ele))</ele>"
            }
            out += "\n        <time>\(fmt.string(from: s.timestamp))</time>"
            if let spd = s.gpsSpeedKmh ?? s.values["010D"] {
                out += "\n        <extensions><speed_kmh>\(String(format: "%.1f", spd))</speed_kmh></extensions>"
            }
            out += "\n      </trkpt>"
        }
        out += "\n    </trkseg>\n  </trk>\n</gpx>\n"
        return out
    }

    public func saveGPXToDocuments(filenamePrefix: String = "carobd_route") -> URL? {
        let gpx = exportGPX()
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = docs.appendingPathComponent("CarOBD/Recordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = Int(Date().timeIntervalSince1970)
        let url = dir.appendingPathComponent("\(filenamePrefix)_\(stamp).gpx")
        do {
            try gpx.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    private func escapeXML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    public func saveCSVToDocuments(filenamePrefix: String = "carobd_log") -> URL? {
        let csv = exportCSV()
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = docs.appendingPathComponent("CarOBD/Recordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = Int(Date().timeIntervalSince1970)
        let url = dir.appendingPathComponent("\(filenamePrefix)_\(stamp).csv")
        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    /// Saves recorded telemetry in standard `.csv` format (`time` + `"Sensor Name (unit)"` columns).
    public func saveTelemetryCSVToDocuments(date: Date = Date()) -> URL? {
        let csv = TelemetryCSVCodec.exportTelemetryCSV(samples: samples, columns: columnOrder)
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = docs.appendingPathComponent("CarOBD/Recordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd HH-mm-ss"
        let url = dir.appendingPathComponent("\(fmt.string(from: date)).csv")
        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    private func escapeCSV(_ s: String) -> String {
        if s.contains(",") || s.contains("\"") {
            return "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return s
    }
}

public struct TripComputer: Sendable {
    public private(set) var startTime: Date?
    public private(set) var lastUpdate: Date?
    public private(set) var elapsedSeconds: TimeInterval = 0
    public private(set) var distanceKm: Double = 0
    public private(set) var maxSpeedKmh: Double = 0
    public private(set) var estimatedFuelLiters: Double = 0
    public private(set) var currentSpeedKmh: Double = 0

    public init() {}

    public var avgSpeedKmh: Double {
        guard elapsedSeconds > 1.0 else { return 0 }
        return distanceKm / (elapsedSeconds / 3600.0)
    }

    public var avgLPer100Km: Double {
        guard distanceKm > 0.05 else { return 0 }
        return (estimatedFuelLiters / distanceKm) * 100.0
    }

    public mutating func reset() {
        startTime = nil
        lastUpdate = nil
        elapsedSeconds = 0
        distanceKm = 0
        maxSpeedKmh = 0
        estimatedFuelLiters = 0
        currentSpeedKmh = 0
    }

    /// Updates distance & estimated fuel from live vehicle speed (`km/h`).
    /// The engine exposes no MAF PID, so fuel is estimated from a cruising
    /// baseline of ~6.5 L/100km.
    public mutating func update(speedKmh: Double, at timestamp: Date = Date()) {
        currentSpeedKmh = max(0, speedKmh)
        maxSpeedKmh = max(maxSpeedKmh, currentSpeedKmh)

        if startTime == nil {
            startTime = timestamp
            lastUpdate = timestamp
            return
        }
        guard let prev = lastUpdate else {
            lastUpdate = timestamp
            return
        }
        let dt = max(0, timestamp.timeIntervalSince(prev))
        lastUpdate = timestamp
        guard dt > 0 && dt < 30.0 else { return }

        elapsedSeconds += dt
        distanceKm += currentSpeedKmh * (dt / 3600.0)

        if currentSpeedKmh > 0 {
            // Baseline estimation (~6.5 L/100km cruising)
            estimatedFuelLiters += (currentSpeedKmh * (dt / 3600.0)) * 0.065
        }
    }
}

public struct AccelerationTimer: Sendable {
    public enum State: String, Sendable {
        case idle = "Idle"
        case armed = "Armed (Hold at 0 km/h)"
        case running = "Running"
        case finished = "Finished"
    }

    public private(set) var state: State = .idle
    public private(set) var runStartTime: Date?
    public private(set) var reached60At: Date?
    public private(set) var time0To60: TimeInterval?
    public private(set) var time0To100: TimeInterval?
    public private(set) var time60To100: TimeInterval?
    public private(set) var peakSpeedKmh: Double = 0
    public private(set) var currentElapsed: TimeInterval = 0

    public init() {}

    public mutating func arm() {
        reset()
        state = .armed
    }

    public mutating func reset() {
        state = .idle
        runStartTime = nil
        reached60At = nil
        time0To60 = nil
        time0To100 = nil
        time60To100 = nil
        peakSpeedKmh = 0
        currentElapsed = 0
    }

    public mutating func update(speedKmh: Double, at timestamp: Date = Date()) {
        peakSpeedKmh = max(peakSpeedKmh, speedKmh)
        switch state {
        case .idle, .finished:
            return
        case .armed:
            if speedKmh >= 2.0 {
                state = .running
                runStartTime = timestamp
                currentElapsed = 0
            }
        case .running:
            guard let start = runStartTime else { return }
            currentElapsed = max(0, timestamp.timeIntervalSince(start))
            if time0To60 == nil && speedKmh >= 60.0 {
                time0To60 = currentElapsed
                reached60At = timestamp
            }
            if time0To100 == nil && speedKmh >= 100.0 {
                time0To100 = currentElapsed
                if let t60 = reached60At {
                    time60To100 = timestamp.timeIntervalSince(t60)
                }
                state = .finished
            }
        }
    }
}
