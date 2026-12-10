import Foundation

public enum OBDSafetyBlockReason: Error, LocalizedError, Equatable, Sendable {
    case permanentlyBlockedFirmwareOrMemoryWrite(String)
    case safeReadOnlyModeActive(String)
    case vehicleMoving(speedKmh: Double)
    case lowBatteryVoltage(voltage: Double)
    case dangerousATCommand(String)

    public var errorDescription: String? {
        switch self {
        case .permanentlyBlockedFirmwareOrMemoryWrite(let cmd):
            return "BLOCKED (Permanent Safety Rail): Firmware/memory/reset command '\(cmd)' is never permitted."
        case .safeReadOnlyModeActive(let op):
            return "BLOCKED (Safe Read-Only Mode): '\(op)' requires disabling Safe Read-Only Mode in Settings."
        case .vehicleMoving(let spd):
            return String(format: "BLOCKED (Motion Interlock): Vehicle is moving (%.1f km/h). Stop completely (0 km/h) first.", spd)
        case .lowBatteryVoltage(let v):
            return String(format: "BLOCKED (Low Voltage Interlock): Battery is %.2f V (< 11.8 V). Start engine or charge battery first.", v)
        case .dangerousATCommand(let cmd):
            return "BLOCKED (OBD Port Protection): Adapter EEPROM/baud command '\(cmd)' is blocked."
        }
    }
}

public struct OBDSafetyContext: Sendable {
    public let safeReadOnlyMode: Bool
    public let vehicleSpeedKmh: Double
    public let batteryVoltage: Double?

    public init(safeReadOnlyMode: Bool, vehicleSpeedKmh: Double, batteryVoltage: Double?) {
        self.safeReadOnlyMode = safeReadOnlyMode
        self.vehicleSpeedKmh = vehicleSpeedKmh
        self.batteryVoltage = batteryVoltage
    }
}

public enum OBDSafetyGuard {
    public static let minimumSafeVoltage: Double = 11.8
    public static let maximumStationarySpeedKmh: Double = 1.0

    /// Commands that are NEVER allowed under any circumstances (ECU flash, memory write, ECU reset, adapter EEPROM).
    private static let permanentlyForbiddenHexPrefixes = [
        "11",   // UDS ECU Reset
        "28",   // UDS Communication Control (can disable CAN traffic!)
        "34",   // UDS Request Download (flash)
        "35",   // UDS Request Upload
        "36",   // UDS Transfer Data (flash)
        "37",   // UDS Request Transfer Exit
        "3D",   // UDS Write Memory By Address
        "85",   // UDS Control DTC Setting (disable DTCs)
        "1002"  // UDS Programming Session (bootloader!)
    ]

    /// Commands that modify ECU state (require Safe Read-Only Mode OFF + 0 km/h + >= 11.8V).
    private static let writeOrControlPrefixes = [
        "04",   // Clear OBD-II DTCs
        "14",   // UDS Clear Diagnostic Information
        "27",   // UDS Security Access (Seed-Key)
        "2E",   // UDS Write Data By Identifier
        "2F",   // UDS Input Output Control (Actuators)
        "30",   // Hyundai/Kia proprietary actuator control command family
        "31",   // UDS Routine Control (Service Routines)
        "1003"  // UDS Extended Diagnostic Session
    ]

    /// Adapter AT commands that can alter ELM327 EEPROM or brick baud rate.
    private static let forbiddenATPrefixes = [
        "ATPP", "ATBRD", "ATIB", "ATBI", "ATKW", "ATMP", "ATSR", "ATSW"
    ]

    /// Validates any raw OBD/UDS/AT command before it is transmitted to the ELM327 adapter.
    public static func validateRawCommand(_ rawCommand: String, context: OBDSafetyContext) throws {
        let normalized = rawCommand
            .uppercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()

        guard !normalized.isEmpty else { return }

        if normalized.hasPrefix("AT") {
            for bad in forbiddenATPrefixes where normalized.hasPrefix(bad) {
                throw OBDSafetyBlockReason.dangerousATCommand(rawCommand)
            }
            return
        }

        for perm in permanentlyForbiddenHexPrefixes where normalized.hasPrefix(perm) {
            throw OBDSafetyBlockReason.permanentlyBlockedFirmwareOrMemoryWrite(rawCommand)
        }

        let isWrite = writeOrControlPrefixes.contains { normalized.hasPrefix($0) }
        if isWrite {
            try validateWriteOperation(named: rawCommand, context: context)
        }
    }

    /// Validates high-level write operations (Service/Coding, Actuators, Clear DTCs, Backup Restore).
    public static func validateWriteOperation(named operation: String, context: OBDSafetyContext) throws {
        if context.safeReadOnlyMode {
            throw OBDSafetyBlockReason.safeReadOnlyModeActive(operation)
        }
        if context.vehicleSpeedKmh > maximumStationarySpeedKmh {
            throw OBDSafetyBlockReason.vehicleMoving(speedKmh: context.vehicleSpeedKmh)
        }
        if let v = context.batteryVoltage, v > 1.0, v < minimumSafeVoltage {
            throw OBDSafetyBlockReason.lowBatteryVoltage(voltage: v)
        }
    }
}
