import Foundation

public enum TemperatureUnitPref: String, Codable, CaseIterable, Sendable {
    case celsius = "°C"
    case fahrenheit = "°F"
}

public enum SpeedUnitPref: String, Codable, CaseIterable, Sendable {
    case kmh = "km/h"
    case mph = "mph"

    public var distanceLabel: String {
        self == .kmh ? "km" : "miles"
    }
}

public enum PressureUnitPref: String, Codable, CaseIterable, Sendable {
    case kpa = "kPa"
    case hpa = "hPa"
    case bar = "bar"
    case psi = "psi"
}

public enum FuelEconomyUnitPref: String, Codable, CaseIterable, Sendable {
    case lPer100Km = "L/100km"
    case kmPerL = "km/L"
    case mpg = "MPG"
}

public enum ELMSpeedProfile: String, Codable, CaseIterable, Sendable {
    case normal = "Normal (Safe)"
    case fast = "Fast (ATAT2 + 100ms)"
    case turbo = "Turbo Clone (ATAT2 + 48ms)"

    public var adaptiveTimingCmd: String {
        switch self {
        case .normal: return "ATAT1"
        case .fast, .turbo: return "ATAT2"
        }
    }

    public var timeoutCmd: String {
        switch self {
        case .normal: return "ATST32" // 50 * 4ms = 200ms
        case .fast: return "ATST19"   // 25 * 4ms = 100ms
        case .turbo: return "ATST0C"  // 12 * 4ms = 48ms
        }
    }
}

public struct SchedulerTuning: Codable, Equatable, Sendable {
    public var heroSecondaryEveryCycles: Int = 2
    public var fastBatchTimeoutScale: Double = 1.0
    public var fastFallbackRequestTimeoutSeconds: Double = 0.4
    public var slowTickMsOverride: Int = 0          // 0 = derive from polling interval
    public var slowRequestTimeoutSeconds: Double = 0.8
    public var slowFallbackTimeoutSeconds: Double = 0.4
    public var slowSecondaryLimit: Int = 6
    public var customRequestTimeoutSeconds: Double = 0.8
    public var demandedCustomTickInterval: Int = 3
    public var coolantIntervalTicks: Int = 3

    public static let `default` = SchedulerTuning()

    public init(
        heroSecondaryEveryCycles: Int = 2,
        fastBatchTimeoutScale: Double = 1.0,
        fastFallbackRequestTimeoutSeconds: Double = 0.4,
        slowTickMsOverride: Int = 0,
        slowRequestTimeoutSeconds: Double = 0.8,
        slowFallbackTimeoutSeconds: Double = 0.4,
        slowSecondaryLimit: Int = 6,
        customRequestTimeoutSeconds: Double = 0.8,
        demandedCustomTickInterval: Int = 3,
        coolantIntervalTicks: Int = 3
    ) {
        self.heroSecondaryEveryCycles = heroSecondaryEveryCycles
        self.fastBatchTimeoutScale = fastBatchTimeoutScale
        self.fastFallbackRequestTimeoutSeconds = fastFallbackRequestTimeoutSeconds
        self.slowTickMsOverride = slowTickMsOverride
        self.slowRequestTimeoutSeconds = slowRequestTimeoutSeconds
        self.slowFallbackTimeoutSeconds = slowFallbackTimeoutSeconds
        self.slowSecondaryLimit = slowSecondaryLimit
        self.customRequestTimeoutSeconds = customRequestTimeoutSeconds
        self.demandedCustomTickInterval = demandedCustomTickInterval
        self.coolantIntervalTicks = coolantIntervalTicks
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        heroSecondaryEveryCycles = try c.decodeIfPresent(Int.self, forKey: .heroSecondaryEveryCycles) ?? 2
        fastBatchTimeoutScale = try c.decodeIfPresent(Double.self, forKey: .fastBatchTimeoutScale) ?? 1.0
        fastFallbackRequestTimeoutSeconds = try c.decodeIfPresent(Double.self, forKey: .fastFallbackRequestTimeoutSeconds) ?? 0.4
        slowTickMsOverride = try c.decodeIfPresent(Int.self, forKey: .slowTickMsOverride) ?? 0
        slowRequestTimeoutSeconds = try c.decodeIfPresent(Double.self, forKey: .slowRequestTimeoutSeconds) ?? 0.8
        slowFallbackTimeoutSeconds = try c.decodeIfPresent(Double.self, forKey: .slowFallbackTimeoutSeconds) ?? 0.4
        slowSecondaryLimit = try c.decodeIfPresent(Int.self, forKey: .slowSecondaryLimit) ?? 6
        customRequestTimeoutSeconds = try c.decodeIfPresent(Double.self, forKey: .customRequestTimeoutSeconds) ?? 0.8
        demandedCustomTickInterval = try c.decodeIfPresent(Int.self, forKey: .demandedCustomTickInterval) ?? 3
        coolantIntervalTicks = try c.decodeIfPresent(Int.self, forKey: .coolantIntervalTicks) ?? 3
    }

    public func sanitized() -> SchedulerTuning {
        var value = self
        value.heroSecondaryEveryCycles = Self.clampedInt(value.heroSecondaryEveryCycles, lower: 1, upper: 12)
        value.fastBatchTimeoutScale = Self.clampedDouble(value.fastBatchTimeoutScale, lower: 0.5, upper: 1.5)
        value.fastFallbackRequestTimeoutSeconds = Self.clampedDouble(value.fastFallbackRequestTimeoutSeconds, lower: 0.15, upper: 1.5)
        if value.slowTickMsOverride > 0 {
            value.slowTickMsOverride = Self.clampedInt(value.slowTickMsOverride, lower: 300, upper: 5000)
        } else if value.slowTickMsOverride < 0 {
            value.slowTickMsOverride = 0
        }
        value.slowRequestTimeoutSeconds = Self.clampedDouble(value.slowRequestTimeoutSeconds, lower: 0.3, upper: 2.0)
        value.slowFallbackTimeoutSeconds = Self.clampedDouble(value.slowFallbackTimeoutSeconds, lower: 0.1, upper: 1.0)
        value.slowSecondaryLimit = Self.clampedInt(value.slowSecondaryLimit, lower: 1, upper: 6)
        value.customRequestTimeoutSeconds = Self.clampedDouble(value.customRequestTimeoutSeconds, lower: 0.3, upper: 2.0)
        value.demandedCustomTickInterval = Self.clampedInt(value.demandedCustomTickInterval, lower: 1, upper: 30)
        value.coolantIntervalTicks = Self.clampedInt(value.coolantIntervalTicks, lower: 1, upper: 30)
        return value
    }

    private static func clampedInt(_ value: Int, lower: Int, upper: Int) -> Int {
        min(upper, max(lower, value))
    }

    private static func clampedDouble(_ value: Double, lower: Double, upper: Double) -> Double {
        guard value.isFinite else { return lower }
        return min(upper, max(lower, value))
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var temperatureUnit: TemperatureUnitPref = .celsius
    public var speedUnit: SpeedUnitPref = .kmh
    public var pressureUnit: PressureUnitPref = .psi
    public var fuelEconomyUnit: FuelEconomyUnitPref = .kmPerL
    public var speedCorrectionFactor: Double = 1.0
    public var pollingIntervalMs: Int = 150
    public var elmSpeedProfile: ELMSpeedProfile = .fast
    public var batchMode01: Bool = true
    public var singleFrameHint: Bool = true
    public var fastSlowTiering: Bool = true  // kept for backwards decode compat
    public var tier2Every: Int = 3           // poll mid-tier PIDs every Nth tick
    public var tier3Every: Int = 15          // poll slow-tier PIDs every Nth tick
    public var schedulerTuning: SchedulerTuning = .default
    public var autoConnectLastDevice: Bool = false
    public var selectedCatalogTitle: String = "Hyundai_i20_1.0_Turbo_BI3"
    public var safeReadOnlyMode: Bool = true
    public var gpsTrackingEnabled: Bool = true
    public var backgroundLoggingEnabled: Bool = true
    public var smartSensorPolling: Bool = true
    /// Full reading + CSV recording: include every supported registered PID,
    /// including optional throttle-position PIDs, without reverting `Throttle`
    /// display or hero source from accelerator pedal `0x49`.
    public var recordAllSensors: Bool = false
    /// Set once the pressure-unit migration to psi has run — users who
    /// deliberately picked kPa afterwards keep it.
    public var pressureUnitMigrated: Bool = false
    /// Same one-time migration pattern for fuel economy → km/L.
    public var fuelEconomyUnitMigrated: Bool = false
    /// Fuel calibration multiplier (0.75...1.35) used to match the car's factory MID.
    public var fuelCalibrationFactor: Double = 1.0
    /// Fuel price per liter used for live buckets, past trips, and future trips.
    public var fuelPricePerLiter: Double = 103.0

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        temperatureUnit = try c.decodeIfPresent(TemperatureUnitPref.self, forKey: .temperatureUnit) ?? .celsius
        speedUnit = try c.decodeIfPresent(SpeedUnitPref.self, forKey: .speedUnit) ?? .kmh
        pressureUnit = try c.decodeIfPresent(PressureUnitPref.self, forKey: .pressureUnit) ?? .psi
        fuelEconomyUnit = try c.decodeIfPresent(FuelEconomyUnitPref.self, forKey: .fuelEconomyUnit) ?? .kmPerL
        speedCorrectionFactor = try c.decodeIfPresent(Double.self, forKey: .speedCorrectionFactor) ?? 1.0
        pollingIntervalMs = try c.decodeIfPresent(Int.self, forKey: .pollingIntervalMs) ?? 150
        elmSpeedProfile = try c.decodeIfPresent(ELMSpeedProfile.self, forKey: .elmSpeedProfile) ?? .fast
        batchMode01 = try c.decodeIfPresent(Bool.self, forKey: .batchMode01) ?? true
        singleFrameHint = try c.decodeIfPresent(Bool.self, forKey: .singleFrameHint) ?? true
        fastSlowTiering = try c.decodeIfPresent(Bool.self, forKey: .fastSlowTiering) ?? true
        tier2Every = try c.decodeIfPresent(Int.self, forKey: .tier2Every) ?? 3
        tier3Every = try c.decodeIfPresent(Int.self, forKey: .tier3Every) ?? 15
        schedulerTuning = try c.decodeIfPresent(SchedulerTuning.self, forKey: .schedulerTuning)?.sanitized() ?? .default
        autoConnectLastDevice = try c.decodeIfPresent(Bool.self, forKey: .autoConnectLastDevice) ?? false
        selectedCatalogTitle = try c.decodeIfPresent(String.self, forKey: .selectedCatalogTitle) ?? "Hyundai_i20_1.0_Turbo_BI3"
        safeReadOnlyMode = try c.decodeIfPresent(Bool.self, forKey: .safeReadOnlyMode) ?? true
        gpsTrackingEnabled = try c.decodeIfPresent(Bool.self, forKey: .gpsTrackingEnabled) ?? true
        backgroundLoggingEnabled = try c.decodeIfPresent(Bool.self, forKey: .backgroundLoggingEnabled) ?? true
        smartSensorPolling = try c.decodeIfPresent(Bool.self, forKey: .smartSensorPolling) ?? true
        recordAllSensors = try c.decodeIfPresent(Bool.self, forKey: .recordAllSensors) ?? false
        pressureUnitMigrated = try c.decodeIfPresent(Bool.self, forKey: .pressureUnitMigrated) ?? false
        if !pressureUnitMigrated {
            if pressureUnit == .kpa { pressureUnit = .psi }
            pressureUnitMigrated = true
        }
        fuelEconomyUnitMigrated = try c.decodeIfPresent(Bool.self, forKey: .fuelEconomyUnitMigrated) ?? false
        if !fuelEconomyUnitMigrated {
            if fuelEconomyUnit == .lPer100Km { fuelEconomyUnit = .kmPerL }
            fuelEconomyUnitMigrated = true
        }
        fuelCalibrationFactor = try c.decodeIfPresent(Double.self, forKey: .fuelCalibrationFactor) ?? 1.0
        fuelCalibrationFactor = min(max(fuelCalibrationFactor, 0.75), 1.35)
        let decodedPrice = try c.decodeIfPresent(Double.self, forKey: .fuelPricePerLiter) ?? 103.0
        fuelPricePerLiter = (decodedPrice.isFinite && decodedPrice >= 0) ? decodedPrice : 103.0
    }
}

public enum AppSettingsStore {
    private static let key = "CarOBD.AppSettings.v1"

    public static func load(defaults: UserDefaults = .standard) -> AppSettings {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return decoded
    }

    public static func save(_ settings: AppSettings, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: key)
        }
    }
}

public enum UnitConverter {
    /// Converts a raw decoded PID value (`fromUnitCode` matching standard OBD unit enum `0...111`)
    /// into the user's preferred units and applies `speedCorrectionFactor` to speed values.
    public static func convert(value: Double, fromUnitCode unitCode: Int?, settings: AppSettings) -> (value: Double, label: String) {
        let baseLabel = CustomPIDDefinition.unitLabel(for: unitCode)
        guard let code = unitCode else {
            return (value, baseLabel)
        }

        switch code {
        // Temperature: 15 = °C, 16 = °F
        case 15:
            if settings.temperatureUnit == .fahrenheit {
                return (value * 9.0 / 5.0 + 32.0, "°F")
            }
            return (value, "°C")
        case 16:
            if settings.temperatureUnit == .celsius {
                return ((value - 32.0) * 5.0 / 9.0, "°C")
            }
            return (value, "°F")

        // Speed: 1 = km/h, 2 = mph
        case 1:
            let corrected = value * settings.speedCorrectionFactor
            if settings.speedUnit == .mph {
                return (corrected * 0.621371, "mph")
            }
            return (corrected, "km/h")
        case 2:
            let corrected = value * settings.speedCorrectionFactor
            if settings.speedUnit == .kmh {
                return (corrected / 0.621371, "km/h")
            }
            return (corrected, "mph")

        // Distance: 3 = km, 4 = miles
        case 3:
            if settings.speedUnit == .mph {
                return (value * 0.621371, "miles")
            }
            return (value, "km")
        case 4:
            if settings.speedUnit == .kmh {
                return (value / 0.621371, "km")
            }
            return (value, "miles")

        // Pressure: 5 = kPa, 47 = psi, 48 = bar, 52 = mbar, 69 = hPa
        case 5, 47, 48, 52, 69:
            let kpa: Double
            switch code {
            case 5: kpa = value
            case 47: kpa = value * 6.89476
            case 48: kpa = value * 100.0
            case 52, 69: kpa = value * 0.1
            default: kpa = value
            }
            switch settings.pressureUnit {
            case .kpa: return (kpa, "kPa")
            case .hpa: return (kpa * 10.0, "hPa")
            case .bar: return (kpa / 100.0, "bar")
            case .psi: return (kpa * 0.145038, "psi")
            }

        // Fuel Economy: 22 = L/100km, 23 = MPG (US), 50 = km/L
        case 22, 23, 50:
            guard value > 0 else { return (value, settings.fuelEconomyUnit.rawValue) }
            let l100: Double
            switch code {
            case 22: l100 = value
            case 23: l100 = 235.214583 / value
            case 50: l100 = 100.0 / value
            default: l100 = value
            }
            switch settings.fuelEconomyUnit {
            case .lPer100Km: return (l100, "L/100km")
            case .kmPerL: return (100.0 / l100, "km/L")
            case .mpg: return (235.214583 / l100, "MPG")
            }

        default:
            return (value, baseLabel)
        }
    }
}
