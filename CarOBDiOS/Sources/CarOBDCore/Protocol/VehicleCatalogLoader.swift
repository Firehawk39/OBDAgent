import Foundation

public struct HyundaiKiaActuator: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let group: String
    public let name: String
    public let codeHex: String
    public let requestHeader: String
    public let responseHeader: String
    public let openSession: String
    public let startCommand: String
    public let stopCommand: String
    public let notes: String
}

public enum VehicleCatalogLoader {
    public static func loadActuators() -> [HyundaiKiaActuator] {
        guard let url = CarOBDResources.bundle.url(forResource: "hyundai_kia_actuators", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            return []
        }
        return decodeActuators(data)
    }

    public static func decodeActuators(_ data: Data) -> [HyundaiKiaActuator] {
        (try? JSONDecoder().decode([HyundaiKiaActuator].self, from: data)) ?? []
    }

    public static func executeActuator(
        _ actuator: HyundaiKiaActuator,
        start: Bool,
        session: ELM327Session,
        safetyContext: OBDSafetyContext = OBDSafetyContext(
            safeReadOnlyMode: true, vehicleSpeedKmh: 0, batteryVoltage: nil
        )
    ) async -> ServiceExecutionResult {
        var logs: [String] = []
        let cmd = start ? actuator.startCommand : actuator.stopCommand
        do {
            try OBDSafetyGuard.validateWriteOperation(named: "Actuator: \(actuator.name)", context: safetyContext)
            try OBDSafetyGuard.validateRawCommand(cmd, context: safetyContext)
            try await session.setTargetECU(header: actuator.requestHeader, receiveFilter: actuator.responseHeader)
            logs.append("ECU \(actuator.requestHeader) (rx \(actuator.responseHeader))")
            if !actuator.openSession.isEmpty {
                try OBDSafetyGuard.validateRawCommand(actuator.openSession, context: safetyContext)
                let s = try await session.sendRaw(actuator.openSession, timeout: 2.0,
                                                  header: actuator.requestHeader, receiveFilter: actuator.responseHeader,
                                                  safetyContext: safetyContext)
                logs.append("> \(actuator.openSession)\n< \(s)")
            }
            let resp = try await session.sendRaw(cmd, timeout: 3.0,
                                                 header: actuator.requestHeader, receiveFilter: actuator.responseHeader,
                                                 safetyContext: safetyContext)
            logs.append("> \(cmd)\n< \(resp)")
            try? await session.setTargetECU(header: "7DF")
            let ok = !resp.localizedCaseInsensitiveContains("ERROR")
                && !resp.localizedCaseInsensitiveContains("NO DATA")
                && !resp.uppercased().contains("7F")
            return ServiceExecutionResult(
                succeeded: ok,
                summary: ok ? "\(actuator.name): \(start ? "Started" : "Stopped")" : "\(actuator.name) returned \(resp)",
                log: logs
            )
        } catch {
            try? await session.setTargetECU(header: "7DF")
            logs.append("ERR: \(error.localizedDescription)")
            return ServiceExecutionResult(succeeded: false, summary: error.localizedDescription, log: logs)
        }
    }
}
