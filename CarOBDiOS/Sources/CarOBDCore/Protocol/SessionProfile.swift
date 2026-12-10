import Foundation

/// Data-driven ELM session behavior for a vehicle and adapter combination.
/// Profiles describe read-side protocol behavior; safety policy remains enforced
/// by `OBDSafetyGuard` at the command boundary.
public struct SessionProfile: Codable, Hashable, Sendable {
    public var id: String
    public var displayName: String
    public var adapter: AdapterProfile
    public var vehicle: VehicleProfile
    public var ecuProfiles: [ECUProfile]
    public var polling: PollingPolicy
    public var freshness: FreshnessPolicy
    public var requestPolicies: [RequestSchedulePolicy]
    public var diagnosticSequences: [DiagnosticSequence]

    public init(
        id: String,
        displayName: String,
        adapter: AdapterProfile = .elm327Default,
        vehicle: VehicleProfile = .hyundaiI20BC3,
        ecuProfiles: [ECUProfile] = [],
        polling: PollingPolicy = .default,
        freshness: FreshnessPolicy = .default,
        requestPolicies: [RequestSchedulePolicy] = RequestSchedulePolicy.hyundaiI20Default,
        diagnosticSequences: [DiagnosticSequence] = DiagnosticSequence.hyundaiI20Default
    ) {
        self.id = id
        self.displayName = displayName
        self.adapter = adapter
        self.vehicle = vehicle
        self.ecuProfiles = ecuProfiles
        self.polling = polling
        self.freshness = freshness
        self.requestPolicies = requestPolicies
        self.diagnosticSequences = diagnosticSequences
    }

    public static let hyundaiI20BC3 = SessionProfile(
        id: "hyundai.i20.bc3",
        displayName: "Hyundai i20 BC3"
    )

    public func schedulePolicy(for id: String, command: String) -> RequestSchedulePolicy? {
        let normalized = command.filter { !$0.isWhitespace }.uppercased()
        return requestPolicies.first(where: { $0.requestID == id })
            ?? requestPolicies.first(where: { $0.command?.filter { !$0.isWhitespace }.uppercased() == normalized })
    }

    public var defaultHeader: String {
        let header = vehicle.defaultHeader.trimmingCharacters(in: .whitespacesAndNewlines)
        return header.isEmpty ? adapter.defaultHeader : header.uppercased()
    }
}

public struct AdapterProfile: Codable, Hashable, Sendable {
    public var kind: AdapterKind
    public var displayName: String
    public var supportsManualFlowControl: Bool
    public var supportsReceiveFiltering: Bool
    public var initializationCommands: [String]
    public var preferredProtocol: String
    public var fallbackProtocol: String?
    public var defaultHeader: String
    public var flowControlData: String
    public var flowControlMode: String
    public var defaultTimeoutSeconds: Double

    public init(
        kind: AdapterKind = .elm327BLE,
        displayName: String = "ELM327",
        supportsManualFlowControl: Bool = true,
        supportsReceiveFiltering: Bool = true,
        initializationCommands: [String],
        preferredProtocol: String,
        fallbackProtocol: String? = nil,
        defaultHeader: String = "7DF",
        flowControlData: String = "300000",
        flowControlMode: String = "1",
        defaultTimeoutSeconds: Double = 2
    ) {
        self.kind = kind
        self.displayName = displayName
        self.supportsManualFlowControl = supportsManualFlowControl
        self.supportsReceiveFiltering = supportsReceiveFiltering
        self.initializationCommands = initializationCommands
        self.preferredProtocol = preferredProtocol
        self.fallbackProtocol = fallbackProtocol
        self.defaultHeader = defaultHeader
        self.flowControlData = flowControlData
        self.flowControlMode = flowControlMode
        self.defaultTimeoutSeconds = defaultTimeoutSeconds
    }

    public static let elm327Default = AdapterProfile(
        initializationCommands: ["ATE0", "ATL0", "ATS0", "ATH1", "ATAL", "ATCAF1", "ATAT1"],
        preferredProtocol: "6",
        fallbackProtocol: "0"
    )

    public static let elm327WiFi = AdapterProfile(kind: .elm327WiFi, displayName: "ELM327 Wi-Fi",
        initializationCommands: ["ATE0", "ATL0", "ATS0", "ATH1", "ATAL", "ATCAF1", "ATAT1"],
        preferredProtocol: "6", fallbackProtocol: "0")

    public static let mock = AdapterProfile(kind: .mock, displayName: "Mock ELM327",
        initializationCommands: ["ATE0", "ATL0", "ATS0", "ATH1", "ATAL", "ATCAF1", "ATAT1"],
        preferredProtocol: "6", fallbackProtocol: "0")
}

public enum AdapterKind: String, Codable, Sendable {
    case elm327BLE
    case elm327WiFi
    case mfiExternalAccessory
    case mock
}

public struct VehicleProfile: Codable, Hashable, Sendable {
    public var make: String
    public var model: String
    public var year: Int?
    public var protocolName: String
    public var defaultHeader: String
    public var receiveFilter: String?

    public init(make: String, model: String, year: Int? = nil, protocolName: String,
                defaultHeader: String = "7DF", receiveFilter: String? = nil) {
        self.make = make
        self.model = model
        self.year = year
        self.protocolName = protocolName
        self.defaultHeader = defaultHeader
        self.receiveFilter = receiveFilter
    }

    public static let hyundaiI20BC3 = VehicleProfile(
        make: "Hyundai", model: "i20 BC3", protocolName: "ISO 15765-4 CAN 11-bit 500 kbps"
    )
}

public struct ECUProfile: Codable, Hashable, Sendable, Identifiable {
    public var id: String { header }
    public var name: String
    public var header: String
    public var receiveFilter: String?
    public var supportedRequests: [String]
    public var probeCommand: String
    public var identityCommand: String?

    public init(name: String, header: String, receiveFilter: String? = nil, supportedRequests: [String] = [],
                probeCommand: String = "1001", identityCommand: String? = "22F187") {
        self.name = name
        self.header = header
        self.receiveFilter = receiveFilter
        self.supportedRequests = supportedRequests
        self.probeCommand = probeCommand
        self.identityCommand = identityCommand
    }
}

public struct PollingPolicy: Codable, Hashable, Sendable {
    public var fastIntervalMilliseconds: Int
    public var slowIntervalMilliseconds: Int
    public var requestTimeoutSeconds: Double
    public var retryCount: Int
    public var retryBackoffMilliseconds: Int
    public var testerPresentCommand: String?
    public var testerPresentHeader: String?
    public var testerPresentIntervalSeconds: Double?

    public init(fastIntervalMilliseconds: Int = 150, slowIntervalMilliseconds: Int = 1000,
                requestTimeoutSeconds: Double = 3, retryCount: Int = 1,
                retryBackoffMilliseconds: Int = 250, testerPresentCommand: String? = nil,
                testerPresentHeader: String? = nil, testerPresentIntervalSeconds: Double? = nil) {
        self.fastIntervalMilliseconds = max(1, fastIntervalMilliseconds)
        self.slowIntervalMilliseconds = max(1, slowIntervalMilliseconds)
        self.requestTimeoutSeconds = max(0.1, requestTimeoutSeconds)
        self.retryCount = max(0, retryCount)
        self.retryBackoffMilliseconds = max(0, retryBackoffMilliseconds)
        self.testerPresentCommand = testerPresentCommand
        self.testerPresentHeader = testerPresentHeader
        self.testerPresentIntervalSeconds = testerPresentIntervalSeconds
    }

    public static let `default` = PollingPolicy()
}

public struct FreshnessPolicy: Codable, Hashable, Sendable {
    public var fastValueLifetimeSeconds: Double
    public var slowValueLifetimeSeconds: Double
    public var customValueLifetimeSeconds: Double

    public init(fastValueLifetimeSeconds: Double = 2, slowValueLifetimeSeconds: Double = 10,
                customValueLifetimeSeconds: Double = 30) {
        self.fastValueLifetimeSeconds = max(0, fastValueLifetimeSeconds)
        self.slowValueLifetimeSeconds = max(0, slowValueLifetimeSeconds)
        self.customValueLifetimeSeconds = max(0, customValueLifetimeSeconds)
    }

    public static let `default` = FreshnessPolicy()
}

public struct RequestSchedulePolicy: Codable, Hashable, Sendable {
    public var requestID: String?
    public var command: String?
    public var tier: RequestTier
    public var intervalTicks: Int

    public init(requestID: String? = nil, command: String? = nil,
                tier: RequestTier, intervalTicks: Int) {
        self.requestID = requestID
        self.command = command?.filter { !$0.isWhitespace }.uppercased()
        self.tier = tier
        self.intervalTicks = max(1, intervalTicks)
    }

    public static let hyundaiI20Default: [RequestSchedulePolicy] = [
        "STD_0C", "STD_0D", "STD_0B", "STD_11", "STD_04", "STD_49"
    ].map { RequestSchedulePolicy(requestID: $0, tier: .fast, intervalTicks: 1) } + [
        "22E001", "22E003", "22E00A", "22E00D"
    ].map { RequestSchedulePolicy(command: $0, tier: .normal, intervalTicks: 3) } + [
        "22E009", "22B002", "22E002"
    ].map { RequestSchedulePolicy(command: $0, tier: .slow, intervalTicks: 15) }
}

public struct DiagnosticSequence: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var ecuHeaders: [String]
    public var commands: [String]
    public var expectedPositiveSID: UInt8?
    public var receiveFilter: String?

    public init(id: String, ecuHeaders: [String], commands: [String],
                expectedPositiveSID: UInt8? = nil, receiveFilter: String? = nil) {
        self.id = id
        self.ecuHeaders = ecuHeaders.map { $0.uppercased() }
        self.commands = commands.map { $0.filter { !$0.isWhitespace }.uppercased() }
        self.expectedPositiveSID = expectedPositiveSID
        self.receiveFilter = receiveFilter
    }

    public static let hyundaiI20Default: [DiagnosticSequence] = [
        DiagnosticSequence(id: "mode01_supported", ecuHeaders: ["7E0", "7E1"],
                           commands: ["0100", "0120", "0140"], expectedPositiveSID: 0x41),
        DiagnosticSequence(id: "uds_dtcs", ecuHeaders: ["7E0", "7E1", "7D1", "7C6", "7A0"],
                           commands: ["190209"], expectedPositiveSID: 0x59),
        DiagnosticSequence(id: "ecu_probe", ecuHeaders: ["7E0", "7E1", "7D1", "7C6", "7A0", "7D4", "7B3"],
                           commands: ["1001", "22F187"])
    ]
}
