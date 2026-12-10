import SwiftUI
import CarOBDCore
import CoreLocation

@main
struct CarOBDApp: App {
    @StateObject private var store = OBDViewModel()

    init() {
        let light = UserDefaults.standard.bool(forKey: "CarOBD.LightTheme")
        let idx = UserDefaults.standard.integer(forKey: "CarOBD.AccentIndex")
        Self.applyNavBarAppearance(light: light, accentIndex: idx)
    }

    static func applyNavBarAppearance(light: Bool, accentIndex: Int = UserDefaults.standard.integer(forKey: "CarOBD.AccentIndex")) {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        let accentUI = (AccentColorPreset(rawValue: accentIndex) ?? .amberGold).uiColor
        let titleColor = light ? UIColor(red: 0.08, green: 0.10, blue: 0.14, alpha: 1.0) : UIColor.white
        let headFont = UIFont(name: "HyundaiSansHeadOffice-Bold", size: 17) ?? UIFont.boldSystemFont(ofSize: 17)
        let largeHeadFont = UIFont(name: "HyundaiSansHeadOffice-Bold", size: 32) ?? UIFont.boldSystemFont(ofSize: 32)
        appearance.backgroundColor = light ? UIColor(red: 0.949, green: 0.957, blue: 0.973, alpha: 1.0) : UIColor.black
        appearance.titleTextAttributes = [.foregroundColor: titleColor, .font: headFont]
        appearance.largeTitleTextAttributes = [.foregroundColor: titleColor, .font: largeHeadFont]
        UINavigationBar.appearance().tintColor = accentUI
        UINavigationBar.appearance().standardAppearance = appearance
        UINavigationBar.appearance().scrollEdgeAppearance = appearance
        UINavigationBar.appearance().compactAppearance = appearance
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .preferredColorScheme(store.useLightTheme ? .light : .dark)
        }
    }
}

enum AdapterConnectionType: String, CaseIterable {
    case ble = "Bluetooth LE"
    case wifi = "Wi-Fi"
}

/// Sensor set required by the currently visible UI, reported by `DashboardView`.
/// `nil` demand means "poll everything" (before the first report, while CSV
/// recording, or when smart sensor polling is disabled).
struct SensorPollDemand: Equatable {
    var standardIDs: Set<UInt8> = []
    var customIDs: Set<String> = []
}

@MainActor
final class OBDViewModel: ObservableObject, MCPToolDelegate {
    @Published var isConnected = false
    @Published var isConnecting = false
    @Published var isDemoMode = false
    @Published var statusText = "Disconnected"
    @Published var adapterInfo = ""
    @Published var connectionType: AdapterConnectionType = AdapterConnectionType(rawValue: UserDefaults.standard.string(forKey: "CarOBD.ConnType") ?? "") ?? .ble
    @Published var wifiHost: String = UserDefaults.standard.string(forKey: "CarOBD.WifiHost") ?? "192.168.0.10"
    @Published var wifiPort: String = UserDefaults.standard.string(forKey: "CarOBD.WifiPort") ?? "35000"
    @Published var selectedBLEDeviceID: UUID? = UserDefaults.standard.string(forKey: "CarOBD.BLEDeviceID").flatMap(UUID.init(uuidString:))
    @Published var selectedBLEDeviceName: String = UserDefaults.standard.string(forKey: "CarOBD.BLEDeviceName") ?? ""
    @Published var useLightTheme: Bool = UserDefaults.standard.bool(forKey: "CarOBD.LightTheme") {
        didSet {
            CSTheme.isLight = useLightTheme
        }
    }
    @Published var accentIndex: Int = UserDefaults.standard.integer(forKey: "CarOBD.AccentIndex") {
        didSet {
            CSTheme.accentIndex = accentIndex
        }
    }
    @Published var liveValues: [UInt8: Double] = [:]
    @Published var customValues: [String: Double] = [:]
    @Published var customTextValues: [String: String] = [:]
    @Published private(set) var obdSnapshot: OBDDataSnapshot = .empty
    @Published var dtcs: [DiagnosticTroubleCode] = []
    @Published var vin: String = "-"
    @Published var terminalLog: [String] = []

    @Published var availablePacks: [String] = []
    @Published var selectedPack: String = ""
    @Published var customPIDs: [CustomPIDDefinition] = []

    @Published var ecuDTCs: [ECUDTCResult] = []
    @Published var freezeFrameValues: [(pid: OBDPIDDefinition, value: Double)] = []
    @Published var mode06Tests: [Mode06Result] = []
    @Published var readinessReport: EmissionReadinessReport?
    @Published var mode09Info: VehicleInfoMode09?
    @Published var serviceRoutines: [ServiceRoutine] = []
    @Published var serviceLog: [String] = []
    @Published var lastServiceResult: String = ""
    @Published var isPollingCustom = false
    @Published var isExecutingService = false

    @Published var settings: AppSettings = AppSettingsStore.load()
    @Published var codingBackups: [CodingBackupRecord] = CodingBackupStore.load()
    @Published var actuators: [HyundaiKiaActuator] = []
    @Published var supportedStandardPIDs: Set<UInt8> = []
    @Published var ecuProbeResults: [ECUProbeResult] = []
    @Published var isECUDiscoveryComplete = false
    @Published var tripComputer = TripComputer()
    @Published var accelTimer = AccelerationTimer()
    @Published var driveTimerAccumulated: TimeInterval = 0
    @Published var driveTimerSegmentStart: Date? = nil
    @Published var driveTimerUserPaused: Bool = false
    @Published var isRecordingCSV = false
    @Published var recordedSampleCount = 0
    @Published var lastCSVURL: URL?
    @Published var lastGPXURL: URL?
    @Published var gpsEnabled = false
    @Published var isDashboardPolling = false
    @Published var lastPollCycleMs = 0
    @Published var lastPriorityPollMs = 0
    @Published var lastPriorityUpdateIntervalMs = 0
    @Published var rpmHistory: [Double] = []
    @Published var speedHistory: [Double] = []
    @Published var boostHistory: [Double] = []
    @Published var coolantHistory: [Double] = []
    @Published var oilTempHistory: [Double] = []
    @Published var throttleHistory: [Double] = []
    @Published var sensorHistories: [String: [Double]] = [:]
    @Published var calculatedSnapshot = CalculatedSensorSnapshot()
    @Published var importedLogs: [ImportedTelemetryLog] = []
    @Published var activeTrip = ActiveTripTracker()
    @Published var savedTrips: [TripRecord] = TripLogbookStore.load()
    @Published var fuelLogs: [FuelFillUpRecord] = FuelLogStore.load()
    @Published var maintenanceItems: [MaintenanceItem] = MaintenanceStore.load()
    @Published var manualOdometerKm: Double = UserDefaults.standard.double(forKey: "CarOBD.ManualOdometerKm")

    @Published var mcpEnabled = false
    @Published var mcpEndpointText = "Off"
    private(set) var uiLayoutInfo: [String: Any] = [:]
    private var lastLoggedLayoutKey: String = ""

    func logEvent(_ message: String, level: LogLevel = .info, category: LogCategory = .app) {
        AppLogger.shared.log(level, category, message)
    }

    func updateUILayout(
        width: Double,
        height: Double,
        safeTop: Double,
        safeBottom: Double,
        safeLeading: Double,
        safeTrailing: Double,
        isWide: Bool,
        verticalSizeClass: String,
        activeTab: String
    ) {
        var info: [String: Any] = [
            "viewport_width_pt": Int(width.rounded()),
            "viewport_height_pt": Int(height.rounded()),
            "safe_area_top_pt": Int(safeTop.rounded()),
            "safe_area_bottom_pt": Int(safeBottom.rounded()),
            "safe_area_leading_pt": Int(safeLeading.rounded()),
            "safe_area_trailing_pt": Int(safeTrailing.rounded()),
            "is_wide": isWide,
            "vertical_size_class": verticalSizeClass,
            "active_tab": activeTab
        ]
        #if canImport(UIKit)
        let screen = UIScreen.main
        info["screen_bounds_pt"] = "\(Int(screen.bounds.width))x\(Int(screen.bounds.height))"
        info["screen_native_px"] = "\(Int(screen.nativeBounds.width))x\(Int(screen.nativeBounds.height))"
        info["screen_scale"] = screen.scale
        #endif
        uiLayoutInfo = info

        let layoutKey = "\(Int(width.rounded()))x\(Int(height.rounded()))|wide=\(isWide)|vsc=\(verticalSizeClass)|tab=\(activeTab)|safeTop=\(Int(safeTop.rounded()))"
        if layoutKey != lastLoggedLayoutKey {
            lastLoggedLayoutKey = layoutKey
            AppLogger.shared.info(.ui, "Layout: \(layoutKey)")
        }
    }

    @Published private(set) var sensorDemand: SensorPollDemand?

    /// Standard PIDs that must stay fresh regardless of the visible page:
    /// inputs consumed by `CalculatedSensorEngine` (boost needs MAP+baro,
    /// fuel rate needs MAF/IAT/lambda/0x5E), `TripComputer`, and the
    /// active-trip tracker. Fast-tier PIDs are unioned in at poll time.
    private static let coreStandardPollIDs: Set<UInt8> = [0x05, 0x0F, 0x10, 0x24, 0x33, 0x42, 0x44, 0x5E]

    func reportSensorDemand(_ demand: SensorPollDemand?) {
        if sensorDemand != demand { sensorDemand = demand }
    }

    let gpsManager = GPSRouteManager()
    let calculatedEngine = CalculatedSensorEngine()

    private var session: ELM327Session?
    private var pollingTask: Task<Void, Never>?
    private var customPollingTask: Task<Void, Never>?
    private var dashboardPollingTask: Task<Void, Never>?
    private var dashboardPollingGeneration: Int = 0
    private var connectionGeneration: Int = 0
    private var lastPriorityUpdateAt: Date?
    private var snapshotValues: [String: SensorValue] = [:]
    private var snapshotTextValues: [String: SensorTextValue] = [:]
    private var snapshotStatuses: [String: SensorDataStatus] = [:]
    private let telemetryRecorder = TelemetryRecorder()
    #if canImport(Network)
    private var mcpServer: MCPHttpServer?
    #endif

    init() {
        CSTheme.isLight = useLightTheme
        CSTheme.accentIndex = accentIndex
        availablePacks = CustomPIDLoader.availablePacks()
        serviceRoutines = HyundaiKiaServiceEngine.loadRoutines()
        actuators = VehicleCatalogLoader.loadActuators()
        if let first = availablePacks.first {
            selectPack(first)
        }
        gpsEnabled = settings.gpsTrackingEnabled
        gpsManager.setBackgroundLogging(settings.backgroundLoggingEnabled)
        AppLogger.shared.info(.app, "OBDViewModel initialized (pack=\(selectedPack), profile=\(settings.elmSpeedProfile.rawValue), batchMode01=\(settings.batchMode01))")
    }

    func scanSupportedPIDsAndECUs() {
        guard let session = session else { return }
        logEvent("scanSupportedPIDsAndECUs started")
        isECUDiscoveryComplete = false
        Task {
            supportedStandardPIDs = await session.scanSupportedMode01PIDs()
            ecuProbeResults = await session.probeECUs()
            isECUDiscoveryComplete = true
            let onlineECUs = ecuProbeResults.filter { $0.responded }.map { $0.header }.joined(separator: ",")
            logEvent("scanSupportedPIDsAndECUs finished: \(supportedStandardPIDs.count) PIDs, ECUs=[\(onlineECUs)]")
        }
    }

    func updateSettings(_ mutate: (inout AppSettings) -> Void) {
        let oldProfile = settings.elmSpeedProfile
        mutate(&settings)
        AppSettingsStore.save(settings)
        if settings.elmSpeedProfile != oldProfile, let session = session {
            let newProfile = settings.elmSpeedProfile
            Task { await session.applySpeedProfile(newProfile) }
        }
    }

    func formattedValue(_ raw: Double, unitCode: Int?) -> (text: String, value: Double, unit: String) {
        let converted = UnitConverter.convert(value: raw, fromUnitCode: unitCode, settings: settings)
        let str = String(format: "%.2f %@", converted.value, converted.label).trimmingCharacters(in: .whitespaces)
        return (str, converted.value, converted.label)
    }

    func selectPack(_ name: String) {
        selectedPack = name
        customPIDs = CustomPIDLoader.loadPack(named: name)
    }

    func toggleMCPServer(_ enabled: Bool) {
        #if canImport(Network)
        if enabled {
            let server = mcpServer ?? MCPHttpServer(port: 8765, delegate: self)
            do {
                try server.start()
                mcpServer = server
                mcpEnabled = true
                let ip = MCPHttpServer.localWiFiIPAddress() ?? "<iphone-ip>"
                mcpEndpointText = "http://\(ip):8765/mcp"
            } catch {
                mcpEnabled = false
                mcpEndpointText = "Error: \(error.localizedDescription)"
            }
        } else {
            mcpServer?.stop()
            mcpEnabled = false
            mcpEndpointText = "Off"
        }
        #endif
    }

    func setLightTheme(_ light: Bool) {
        useLightTheme = light
        CSTheme.isLight = light
        UserDefaults.standard.set(light, forKey: "CarOBD.LightTheme")
        CarOBDApp.applyNavBarAppearance(light: light, accentIndex: accentIndex)
    }

    func setAccentIndex(_ idx: Int) {
        accentIndex = idx
        CSTheme.accentIndex = idx
        UserDefaults.standard.set(idx, forKey: "CarOBD.AccentIndex")
        CarOBDApp.applyNavBarAppearance(light: useLightTheme, accentIndex: idx)
    }

    func selectBLEDevice(id: UUID?, name: String) {
        selectedBLEDeviceID = id
        selectedBLEDeviceName = name
        UserDefaults.standard.set(id?.uuidString, forKey: "CarOBD.BLEDeviceID")
        UserDefaults.standard.set(name, forKey: "CarOBD.BLEDeviceName")
    }

    func setConnectionType(_ type: AdapterConnectionType) {
        connectionType = type
        UserDefaults.standard.set(type.rawValue, forKey: "CarOBD.ConnType")
    }

    func saveWiFiEndpoint(host: String, port: String) {
        wifiHost = host
        wifiPort = port
        UserDefaults.standard.set(host, forKey: "CarOBD.WifiHost")
        UserDefaults.standard.set(port, forKey: "CarOBD.WifiPort")
    }

    func connectSelectedAdapter() {
        switch connectionType {
        case .ble:
            connectBLE(deviceID: selectedBLEDeviceID, deviceName: selectedBLEDeviceName)
        case .wifi:
            connectWiFi(host: wifiHost, port: UInt16(wifiPort) ?? 35000)
        }
    }

    func connectMock() {
        isDemoMode = true
        connect(using: MockTransport(dynamicSimulation: true), label: "Demo ELM327")
    }

    func connectBLE(deviceID: UUID? = nil, deviceName: String? = nil) {
        isDemoMode = false
        let targetID = deviceID ?? selectedBLEDeviceID
        let label = (deviceName?.isEmpty == false ? deviceName! : (selectedBLEDeviceName.isEmpty ? "BLE Adapter" : selectedBLEDeviceName))
        #if canImport(CoreBluetooth)
        let ble = BLETransport(targetPeripheralUUID: targetID)
        // Adapter pulled / out of range / powered off → drop the session
        // immediately instead of polling a dead link until the watchdog fires.
        ble.onUnexpectedDisconnect = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isConnected else { return }
                self.disconnect()
                self.logEvent("BLE link lost — adapter disconnected")
            }
        }
        connect(using: ble, label: label)
        #endif
    }

    func connectWiFi(host: String = "192.168.0.10", port: UInt16 = 35000) {
        isDemoMode = false
        saveWiFiEndpoint(host: host, port: String(port))
        #if canImport(Network)
        if let transport = try? WiFiTransport(host: host, port: port) {
            connect(using: transport, label: "Wi-Fi \(host):\(port)")
        }
        #endif
    }

    private func connect(using transport: OBDTransport, label: String) {
        connectionGeneration += 1
        let connectGeneration = connectionGeneration
        pollingTask?.cancel()
        pollingTask = nil
        customPollingTask?.cancel()
        customPollingTask = nil
        isPollingCustom = false
        dashboardPollingGeneration += 1
        dashboardPollingTask?.cancel()
        dashboardPollingTask = nil
        isDashboardPolling = false
        lastPriorityPollMs = 0
        lastPriorityUpdateIntervalMs = 0
        lastPriorityUpdateAt = nil
        isECUDiscoveryComplete = false
        ecuProbeResults = []
        isConnecting = true
        clearTelemetryState()
        statusText = "Connecting to ELM (\(label))..."
        logEvent("connect(\(label)) started")
        let adapterProfile: AdapterProfile
        if label.localizedCaseInsensitiveContains("wi-fi") {
            adapterProfile = .elm327WiFi
        } else if label.localizedCaseInsensitiveContains("demo") {
            adapterProfile = .mock
        } else {
            adapterProfile = .elm327Default
        }
        let sessionProfile = SessionProfile(
            id: "hyundai.i20.bc3.\(adapterProfile.kind.rawValue)",
            displayName: "Hyundai i20 BC3",
            adapter: adapterProfile
        )
        let newSession = ELM327Session(transport: transport, profile: sessionProfile)
        self.session = newSession
        Task {
            do {
                adapterInfo = try await newSession.initialize()
                guard connectionGeneration == connectGeneration else { return }
                isConnected = true
                // A vehicle's supported-PID set is effectively static. Use the
                // cached set for instant first paint, then refresh the scan in
                // the background — a stale cache or different vehicle self-corrects.
                let cachedPIDs = Self.loadCachedSupportedPIDs()
                if cachedPIDs.isEmpty {
                    statusText = "ELM Connected (\(adapterInfo)) • Scanning supported PIDs..."
                    supportedStandardPIDs = await newSession.scanSupportedMode01PIDs()
                    Self.saveCachedSupportedPIDs(supportedStandardPIDs)
                } else {
                    supportedStandardPIDs = cachedPIDs
                }
                guard connectionGeneration == connectGeneration else { return }
                // Start live Mode 01 updates as soon as the primary ECU is
                // identified. The slower all-ECU probe and VIN queries follow
                // while the fast polling lane is already running.
                isConnecting = false
                statusText = "Connected • \(supportedStandardPIDs.count) PIDs • Discovering ECUs..."
                logEvent("Primary ECU ready; starting live polling before full ECU discovery")
                toggleDashboardPolling()
                if !cachedPIDs.isEmpty {
                    Task { [weak self] in
                        let fresh = await newSession.scanSupportedMode01PIDs()
                        guard let self, self.connectionGeneration == connectGeneration else { return }
                        if fresh != self.supportedStandardPIDs {
                            self.supportedStandardPIDs = fresh
                            Self.saveCachedSupportedPIDs(fresh)
                            self.logEvent("Supported PID refresh: \(fresh.count) PIDs")
                        }
                    }
                }
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard connectionGeneration == connectGeneration else { return }
                ecuProbeResults = await newSession.probeECUs()
                guard connectionGeneration == connectGeneration else { return }
                isECUDiscoveryComplete = true
                await fetchVIN()
                guard connectionGeneration == connectGeneration else { return }
                let onlineECUs = ecuProbeResults.filter { $0.responded }.count
                statusText = "Connected • \(supportedStandardPIDs.count) PIDs • \(onlineECUs) ECUs"
                logEvent("connect(\(label)) success: \(statusText)")
            } catch {
                guard connectionGeneration == connectGeneration else { return }
                isConnecting = false
                isConnected = false
                isDemoMode = false
                statusText = "Error: \(error.localizedDescription)"
                logEvent("connect(\(label)) failed: \(error.localizedDescription)")
            }
        }
    }

    private static let supportedPIDsCacheKey = "CarOBD.SupportedMode01PIDs.v1"

    private static func loadCachedSupportedPIDs() -> Set<UInt8> {
        let raw = UserDefaults.standard.array(forKey: supportedPIDsCacheKey) as? [Int] ?? []
        return Set(raw.compactMap { UInt8(exactly: $0) })
    }

    private static func saveCachedSupportedPIDs(_ pids: Set<UInt8>) {
        UserDefaults.standard.set(pids.map { Int($0) }, forKey: supportedPIDsCacheKey)
    }

    /// Drops all live telemetry so gauges/sparklines/MCP never present values
    /// from a previous session after the adapter or vehicle goes away.
    private func clearTelemetryState() {
        liveValues = [:]
        customValues = [:]
        customTextValues = [:]
        rpmHistory = []
        speedHistory = []
        boostHistory = []
        coolantHistory = []
        oilTempHistory = []
        throttleHistory = []
        sensorHistories = [:]
        calculatedSnapshot = CalculatedSensorSnapshot()
        snapshotValues = [:]
        snapshotTextValues = [:]
        snapshotStatuses = [:]
        obdSnapshot = .empty
        ecuProbeResults = []
        supportedStandardPIDs = []
        lastPriorityUpdateAt = nil
    }

    /// Canonical engine-oil-temperature PID: exact "[ECM] Engine oil
    /// temperature" first, then any "Engine oil temperature" name that is not
    /// the unrelated "variable oil pump" sensor (which decodes to -273°C).
    private func engineOilTempPID() -> CustomPIDDefinition? {
        customPIDs.first { $0.name == "[ECM] Engine oil temperature" }
            ?? customPIDs.first {
                $0.name.localizedCaseInsensitiveContains("Engine oil temperature")
                    && !$0.name.localizedCaseInsensitiveContains("variable oil pump")
            }
    }

    func disconnect() {
        connectionGeneration += 1
        pollingTask?.cancel()
        pollingTask = nil
        customPollingTask?.cancel()
        customPollingTask = nil
        dashboardPollingGeneration += 1
        dashboardPollingTask?.cancel()
        dashboardPollingTask = nil
        isPollingCustom = false
        isDashboardPolling = false
        isECUDiscoveryComplete = false
        isConnecting = false
        isDemoMode = false
        updateDriveTimerForEngineState(at: Date(), forceStop: true)
        if isRecordingCSV { stopCSVRecording() }
        if activeTrip.isActive { finishAndSaveTrip() }
        let sessionToDisconnect = session
        session = nil
        isConnected = false
        adapterInfo = ""
        statusText = "Disconnected"
        clearTelemetryState()
        Task {
            await sessionToDisconnect?.disconnect()
            // A fast reconnect may already own the view model. Do not let the
            // old disconnect completion overwrite the new connection state.
            if self.session == nil {
                isConnected = false
                adapterInfo = ""
                statusText = "Disconnected"
            }
        }
    }

    func toggleDashboardPolling() {
        if isDashboardPolling {
            dashboardPollingGeneration += 1
            dashboardPollingTask?.cancel()
            dashboardPollingTask = nil
            isDashboardPolling = false
            logEvent("Dashboard polling stopped")
            return
        }

        // A completed Task can remain stored after a connection failure. Clear it
        // before starting a new generation so reconnecting cannot toggle it off.
        dashboardPollingTask?.cancel()
        dashboardPollingTask = nil
        guard isConnected, let session = session else {
            isDashboardPolling = false
            logEvent("Dashboard polling not started: adapter is disconnected", level: .warn, category: .poll)
            return
        }

        dashboardPollingGeneration += 1
        let generation = dashboardPollingGeneration
        isDashboardPolling = true
        logEvent("Dashboard polling started")
        if !activeTrip.isActive { startTrip() }
        dashboardPollingTask = Task { [weak self] in
            guard let self = self else { return }
            await session.applySpeedProfile(self.settings.elmSpeedProfile)
            // Start on tick 1 so the first cycle contains only fast requests;
            // tick 0 would also make every normal/slow tier due at startup.
            var tick = 1
            var nextStandardRequestTick: [UInt8: Int] = [:]
            var nextCustomRequestTick: [String: Int] = [:]

            defer {
                // An old task must never clear the state of a newer connection.
                if self.dashboardPollingGeneration == generation {
                    self.dashboardPollingTask = nil
                    self.isDashboardPolling = false
                    self.logEvent("Dashboard polling stopped")
                }
            }

            // ── Tier definitions ─────────────────────────────────────────────
            // Tier 1 (every tick):  RPM, speed, MAP/boost, TPS, engine load,
            //                       O2/lambda (0x49) — the 6 that need 10 Hz.

            // Tier 2 (every tier2Every ticks):  coolant, throttle 2, voltage,
            //                       oil temp (22E001), boost throttle (22E003),
            //                       knock/misfire (22E00A, 22E00D) — ~3 Hz.

            // Tier 3 (every tier3Every ticks):  odometer (22E009, 22B002),
            //                       GPF differential pressure (22E002),
            //                       injector pulse widths (22E002) — ~1 Hz.
            // ─────────────────────────────────────────────────────────────────

            // Watchdog: cheap ELM327 clones + iOS BLE can wedge into multi-second
            // stalls (measured up to 15s with zero traffic). If every request in
            // a cycle fails repeatedly, the link is likely dead — reconnect.
            var consecutiveDeadCycles = 0
            var lastWatchdogReconnect = Date.distantPast

            while !Task.isCancelled {
                let cycleStart = Date()
                await session.sendTesterPresentIfDue(at: cycleStart)
                let t2 = max(1, settings.fastSlowTiering ? settings.tier2Every : 1)
                let t3 = max(1, settings.fastSlowTiering ? settings.tier3Every : 1)
                let isTier2 = (tick % t2 == 0)
                let isTier3 = (tick % t3 == 0)

                // ── Standard OBD-II PIDs ──────────────────────────────────────
                let allStd = supportedStandardPIDs.isEmpty
                    ? PIDRegistry.standardPIDs
                    : PIDRegistry.standardPIDs.filter { supportedStandardPIDs.contains($0.id) }
                let mode01Header = session.profile.ecuProfiles.first(where: {
                    $0.supportedRequests.contains("0100")
                })?.header ?? "7E0"
                let standardRequests = allStd.map { pid in
                    let id = String(format: "STD_%02X", pid.id)
                    let policy = session.profile.schedulePolicy(for: id, command: pid.command)
                    let tier = policy?.tier ?? .normal
                    let interval = pollInterval(for: tier, policy: policy, tier2: t2, tier3: t3,
                                                tieringEnabled: settings.fastSlowTiering)
                    return RequestDefinition(
                        id: id, command: pid.command, header: mode01Header, tier: tier, intervalTicks: interval
                    )
                }
                let fastStandardIDs = Set(standardRequests.filter { $0.tier == .fast }.map(\.id))
                let fastStandardToPoll = allStd.filter {
                    fastStandardIDs.contains(String(format: "STD_%02X", $0.id))
                }
                for pid in allStd where !fastStandardIDs.contains(String(format: "STD_%02X", pid.id)) {
                    let requestID = String(format: "STD_%02X", pid.id)
                    guard let request = standardRequests.first(where: { $0.id == requestID }) else { continue }
                    if nextStandardRequestTick[pid.id] == nil {
                        let interval = request.intervalTicks
                        nextStandardRequestTick[pid.id] = ((tick + interval - 1) / interval) * interval
                    }
                }
                // Smart sensor polling: when the visible UI reports which
                // sensors are on screen, skip secondary standard PIDs and
                // custom groups nobody is displaying. nil demand (first
                // launch, CSV recording, or smart polling disabled) polls all.
                let pollDemand = (settings.smartSensorPolling && !isRecordingCSV) ? sensorDemand : nil
                let alwaysStandardPollIDs = Set(fastStandardToPoll.map(\.id)).union(Self.coreStandardPollIDs)
                let stdPollAllowed = { (id: UInt8) -> Bool in
                    guard let demand = pollDemand else { return true }
                    return alwaysStandardPollIDs.contains(id) || demand.standardIDs.contains(id)
                }
                let dueStandardCandidates = allStd.enumerated().compactMap { index, pid -> (Int, OBDPIDDefinition, Int)? in
                    let requestID = String(format: "STD_%02X", pid.id)
                    guard !fastStandardIDs.contains(requestID), stdPollAllowed(pid.id),
                          let dueTick = nextStandardRequestTick[pid.id], dueTick <= tick else { return nil }
                    return (index, pid, dueTick)
                }.sorted {
                    $0.2 == $1.2 ? $0.0 < $1.0 : $0.2 < $1.2
                }
                let secondaryStandardToPoll = dueStandardCandidates.prefix(6).map { $0.1 }
                for pid in secondaryStandardToPoll {
                    let requestID = String(format: "STD_%02X", pid.id)
                    let interval = standardRequests.first(where: { $0.id == requestID })?.intervalTicks ?? 1
                    nextStandardRequestTick[pid.id] = tick + interval
                }
                let stdToPoll = fastStandardToPoll + secondaryStandardToPoll

                let fastStdVals = await session.queryMode01Batch(
                    fastStandardToPoll,
                    useBatch: settings.batchMode01,
                    singleFrameHint: settings.singleFrameHint,
                    header: mode01Header
                )
                guard !Task.isCancelled, dashboardPollingGeneration == generation else { break }
                let priorityUpdateAt = Date()
                lastPriorityPollMs = Int(priorityUpdateAt.timeIntervalSince(cycleStart) * 1000)
                if let previousPriorityUpdateAt = lastPriorityUpdateAt {
                    lastPriorityUpdateIntervalMs = Int(priorityUpdateAt.timeIntervalSince(previousPriorityUpdateAt) * 1000)
                }
                lastPriorityUpdateAt = priorityUpdateAt
                var nextLiveValues = liveValues
                for (k, v) in fastStdVals { nextLiveValues[k] = v }
                // PIDs that were polled but returned no data must not keep
                // showing their last value — drop them so gauges reflect the
                // real link state instead of freezing on stale readings.
                for pid in fastStandardToPoll where fastStdVals[pid.id] == nil {
                    nextLiveValues.removeValue(forKey: pid.id)
                }
                // Publish the latency-sensitive standard OBD values before the
                // slower custom PID queue begins. A missing custom ECU response
                // must not hold RPM/speed/throttle updates hostage.
                liveValues = nextLiveValues
                let commitTime = Date()
                let now = commitTime
                for (pid, value) in fastStdVals {
                    let key = "STD_\(String(format: "%02X", pid))"
                    snapshotValues[key] = SensorValue(
                        value: value, updatedAt: commitTime,
                        lifetimeSeconds: session.profile.schedulePolicy(
                            for: "STD_\(String(format: "%02X", pid))",
                            command: String(format: "01%02X", pid)
                        )?.tier == .fast
                            ? session.profile.freshness.fastValueLifetimeSeconds
                            : session.profile.freshness.slowValueLifetimeSeconds
                    )
                    snapshotStatuses.removeValue(forKey: key)
                }
                for pid in fastStandardToPoll where fastStdVals[pid.id] == nil {
                    snapshotStatuses["STD_\(String(format: "%02X", pid.id))"] = .error
                }
                if !supportedStandardPIDs.isEmpty {
                    for pid in PIDRegistry.standardPIDs where !supportedStandardPIDs.contains(pid.id) {
                        snapshotStatuses["STD_\(String(format: "%02X", pid.id))"] = .unavailable
                    }
                }
                tripComputer.update(
                    speedKmh: (liveValues[0x0D] ?? 0) * settings.speedCorrectionFactor,
                    mafGramsPerSec: liveValues[0x10], at: now
                )
                accelTimer.update(speedKmh: (liveValues[0x0D] ?? 0) * settings.speedCorrectionFactor, at: now)
                let calcSnap = calculatedEngine.update(
                    standardValues: liveValues,
                    speedCorrectionFactor: settings.speedCorrectionFactor,
                    gpsSpeedKmh: gpsEnabled ? gpsManager.latestSpeedKmh : nil,
                    gpsAltitudeMeters: gpsEnabled ? gpsManager.latestAltitudeMeters : nil,
                    at: now
                )
                calculatedSnapshot = calcSnap
                for (name, value) in calcSnap.valuesByName {
                    let key = "CALC_\(name)"
                    snapshotValues[key] = SensorValue(
                        value: value, updatedAt: commitTime,
                        lifetimeSeconds: session.profile.freshness.fastValueLifetimeSeconds
                    )
                    if liveValues[0x0C] == nil || liveValues[0x0D] == nil {
                        snapshotStatuses[key] = .error
                    } else {
                        snapshotStatuses.removeValue(forKey: key)
                    }
                }
                obdSnapshot = OBDDataSnapshot(
                    generation: generation, committedAt: commitTime, values: snapshotValues,
                    textValues: snapshotTextValues, statuses: snapshotStatuses
                )
                if let rpm = fastStdVals[0x0C] { appendHistory(&rpmHistory, value: rpm) }
                if let speed = fastStdVals[0x0D] {
                    appendHistory(&speedHistory, value: speed * settings.speedCorrectionFactor)
                }
                if let ect = fastStdVals[0x05] { appendHistory(&coolantHistory, value: ect) }
                if let tps = fastStdVals[0x11] { appendHistory(&throttleHistory, value: tps) }
                if let boostPsi = calcSnap.valuesByName["Calculated boost (psi)"] {
                    appendHistory(&boostHistory, value: boostPsi)
                    appendSensorHistory(key: "CALC_BOOST", value: boostPsi)
                }
                for (pidId, value) in fastStdVals {
                    appendSensorHistory(key: "STD_\(String(format: "%02X", pidId))", value: value)
                }

                let secondaryStdVals = await session.queryMode01Batch(
                    secondaryStandardToPoll,
                    useBatch: settings.batchMode01,
                    singleFrameHint: settings.singleFrameHint,
                    header: mode01Header
                )
                guard !Task.isCancelled, dashboardPollingGeneration == generation else { break }
                var stdVals = fastStdVals
                for (pid, value) in secondaryStdVals { stdVals[pid] = value }
                var updatedLiveValues = liveValues
                for (pid, value) in secondaryStdVals { updatedLiveValues[pid] = value }
                for pid in secondaryStandardToPoll where secondaryStdVals[pid.id] == nil {
                    updatedLiveValues.removeValue(forKey: pid.id)
                }
                if updatedLiveValues != liveValues {
                    liveValues = updatedLiveValues
                }
                if !secondaryStdVals.isEmpty {
                    let secondaryCommitTime = Date()
                    for (pid, value) in secondaryStdVals {
                        let key = "STD_\(String(format: "%02X", pid))"
                        snapshotValues[key] = SensorValue(
                            value: value, updatedAt: secondaryCommitTime,
                            lifetimeSeconds: session.profile.freshness.slowValueLifetimeSeconds
                        )
                        snapshotStatuses.removeValue(forKey: key)
                        switch pid {
                        case 0x05: appendHistory(&coolantHistory, value: value)
                        case 0x11: appendHistory(&throttleHistory, value: value)
                        default: break
                        }
                        appendSensorHistory(key: key, value: value)
                    }
                }
                for pid in secondaryStandardToPoll where secondaryStdVals[pid.id] == nil {
                    snapshotStatuses["STD_\(String(format: "%02X", pid.id))"] = .error
                }
                let standardCommitTime = Date()
                obdSnapshot = OBDDataSnapshot(
                    generation: generation, committedAt: standardCommitTime, values: snapshotValues,
                    textValues: snapshotTextValues, statuses: snapshotStatuses
                )

                // ── Custom PIDs ───────────────────────────────────────────────
                let offlineECUHeaders = Set(ecuProbeResults.filter { !$0.responded }.map(\.header))
                // Engine oil temperature feeds the active-trip tracker and
                // most dashboard pages, so it stays in the always-on set.
                let alwaysCustomPollIDs: Set<String> = engineOilTempPID().map { [$0.id] } ?? []
                let eligibleCustom = isECUDiscoveryComplete
                    ? customPIDs.filter {
                        !offlineECUHeaders.contains($0.effectiveHeader)
                            && (pollDemand == nil || alwaysCustomPollIDs.contains($0.id)
                                || pollDemand?.customIDs.contains($0.id) == true)
                    }
                    : []
                let customRequests = eligibleCustom.map { pid in
                    let policy = session.profile.schedulePolicy(for: pid.id, command: pid.command)
                    let tier = policy?.tier ?? .normal
                    let interval = pollInterval(for: tier, policy: policy, tier2: t2, tier3: t3,
                                                tieringEnabled: settings.fastSlowTiering)
                    let command = pid.command.uppercased()
                    return RequestDefinition(id: pid.id, command: command, header: pid.effectiveHeader,
                                             tier: tier, intervalTicks: interval)
                }
                // Keep the adapter available for the next fast Mode 01 cycle:
                // service one due custom command group per cycle instead of
                // draining every due group in a long serial burst.
                var customGroupOrder: [String] = []
                var customGroups: [String: [RequestDefinition]] = [:]
                for request in customRequests {
                    let key = request.groupingKey
                    if customGroups[key] == nil { customGroupOrder.append(key) }
                    customGroups[key, default: []].append(request)
                }
                for key in customGroupOrder {
                    guard let group = customGroups[key],
                          let interval = group.map(\.intervalTicks).min() else { continue }
                    if nextCustomRequestTick[key] == nil {
                        nextCustomRequestTick[key] = ((tick + interval - 1) / interval) * interval
                    }
                }
                // On slow adapters (cheap ELM327 clones) serving one custom
                // group every tick stretches the cycle enough to halve the
                // fast-value update rate. Skip custom service on alternating
                // ticks when the last cycle was slow so fast Mode 01 values
                // publish roughly twice as often; custom sensors have a 30s
                // freshness lifetime and are unaffected.
                let customServiceStride = lastPollCycleMs > 350 ? 2 : 1
                let customServiceDue = customServiceStride == 1 || (tick % customServiceStride) == 0
                let dueCustomGroupKey = customServiceDue ? customGroupOrder
                    .filter { (nextCustomRequestTick[$0] ?? Int.max) <= tick }
                    .min {
                        let lhs = nextCustomRequestTick[$0] ?? Int.max
                        let rhs = nextCustomRequestTick[$1] ?? Int.max
                        if lhs == rhs {
                            return (customGroupOrder.firstIndex(of: $0) ?? Int.max)
                                < (customGroupOrder.firstIndex(of: $1) ?? Int.max)
                        }
                        return lhs < rhs
                    } : nil
                let customToPoll: [CustomPIDDefinition]
                if let dueCustomGroupKey, let group = customGroups[dueCustomGroupKey] {
                    let interval = group.map(\.intervalTicks).min() ?? 1
                    nextCustomRequestTick[dueCustomGroupKey] = tick + interval
                    customToPoll = eligibleCustom.filter {
                        "\($0.effectiveHeader):\($0.command.filter { !$0.isWhitespace }.uppercased())" == dueCustomGroupKey
                    }
                } else {
                    customToPoll = []
                }
                let batch = await session.queryCustomPIDs(customToPoll)
                let textChanges = await session.customTextChanges()
                guard !Task.isCancelled, dashboardPollingGeneration == generation else { break }
                let customCommitTime = Date()
                var nextCustomValues = customValues
                for (k, v) in batch { nextCustomValues[k] = v }
                for id in textChanges.current.keys { nextCustomValues.removeValue(forKey: id) }
                let successfulCustomIDs = Set(batch.keys).union(textChanges.updated.keys)
                // Drop values for custom PIDs that were attempted but unanswered
                // so widgets don't freeze on stale readings when the link drops.
                for pid in customToPoll where !successfulCustomIDs.contains(pid.id) {
                    nextCustomValues.removeValue(forKey: pid.id)
                }

                // Extend the fast immutable snapshot with custom results. Each
                // request group keeps its own response timestamp; unanswered
                // values retain prior timestamps and naturally age to stale.
                for (id, value) in batch {
                    let isSlow = customPIDs.first(where: { $0.id == id }).map {
                        session.profile.schedulePolicy(for: $0.id, command: $0.command)?.tier == .slow
                    } ?? false
                    snapshotValues["CUST_\(id)"] = SensorValue(
                        value: value, updatedAt: customCommitTime,
                        lifetimeSeconds: isSlow
                            ? session.profile.freshness.slowValueLifetimeSeconds
                            : session.profile.freshness.customValueLifetimeSeconds
                    )
                    snapshotStatuses.removeValue(forKey: "CUST_\(id)")
                }
                for id in textChanges.removed { snapshotTextValues.removeValue(forKey: "CUST_\(id)") }
                for id in textChanges.current.keys {
                    snapshotValues.removeValue(forKey: "CUST_\(id)")
                    snapshotStatuses.removeValue(forKey: "CUST_\(id)")
                }
                for (id, value) in textChanges.updated {
                    snapshotTextValues["CUST_\(id)"] = SensorTextValue(
                        value: value, updatedAt: customCommitTime,
                        lifetimeSeconds: session.profile.freshness.customValueLifetimeSeconds
                    )
                    snapshotStatuses.removeValue(forKey: "CUST_\(id)")
                }
                for pid in customToPoll where !successfulCustomIDs.contains(pid.id) {
                    snapshotStatuses["CUST_\(pid.id)"] = .error
                }
                if !offlineECUHeaders.isEmpty {
                    for pid in customPIDs where offlineECUHeaders.contains(pid.effectiveHeader) {
                        snapshotStatuses["CUST_\(pid.id)"] = .unavailable
                    }
                }
                customValues = nextCustomValues
                customTextValues = textChanges.current

                let cycleMs = Int(Date().timeIntervalSince(cycleStart) * 1000)
                lastPollCycleMs = cycleMs
                tick += 1

                if tick == 2 || tick % 25 == 0 || cycleMs > 600 || liveValues[0x0C] == nil {
                    let rpmStr = liveValues[0x0C].map { String(format: "%.0f", $0) } ?? "nil"
                    let level: LogLevel = (liveValues[0x0C] == nil || cycleMs > 800) ? .warn : .debug
                    AppLogger.shared.log(level, .poll,
                        "tick=\(tick) t2=\(isTier2) t3=\(isTier3) priority=\(lastPriorityPollMs)ms " +
                        "interval=\(lastPriorityUpdateIntervalMs)ms cycle=\(cycleMs)ms " +
                        "std=\(stdVals.count)/\(stdToPoll.count) cust=\(batch.count)/\(customToPoll.count) rpm=\(rpmStr)")
                }

                obdSnapshot = OBDDataSnapshot(
                    generation: generation, committedAt: customCommitTime, values: snapshotValues,
                    textValues: snapshotTextValues, statuses: snapshotStatuses
                )
                updateDriveTimerForEngineState(at: now)

                if activeTrip.isActive {
                    let oilPid = engineOilTempPID()
                    let oilC = oilPid.flatMap { customValues[$0.id] }
                    activeTrip.update(
                        obdSpeedKmh: liveValues[0x0D].map { $0 * settings.speedCorrectionFactor },
                        gpsSpeedKmh: gpsEnabled ? gpsManager.latestSpeedKmh : nil,
                        rpm: liveValues[0x0C],
                        fuelRateLh: calcSnap.valuesByName["Calculated instant fuel rate (L/h)"],
                        boostPsi: calcSnap.valuesByName["Calculated boost (psi)"],
                        coolantC: liveValues[0x05],
                        oilTempC: oilC,
                        latitude: gpsEnabled ? gpsManager.latestCoordinate?.latitude : nil,
                        longitude: gpsEnabled ? gpsManager.latestCoordinate?.longitude : nil,
                        altitudeMeters: gpsEnabled ? gpsManager.latestAltitudeMeters : nil,
                        throttlePct: liveValues[0x11],
                        at: now
                    )
                }

                if let oilPid = engineOilTempPID(),
                   let oilVal = batch[oilPid.id] {
                    appendHistory(&oilTempHistory, value: oilVal)
                    appendSensorHistory(key: "CUST_\(oilPid.id)", value: oilVal)
                }
                for (custId, val) in batch {
                    appendSensorHistory(key: "CUST_\(custId)", value: val)
                }

                if isRecordingCSV {
                    var snap: [String: Double] = [:]
                    for p in PIDRegistry.standardPIDs {
                        if let v = liveValues[p.id] {
                            let header = p.unit.isEmpty ? "\(p.name) ()" : "\(p.name) (\(p.unit))"
                            snap[header] = v
                        }
                    }
                    for p in customPIDs {
                        if let v = customValues[p.id] {
                            let u = p.unitLabel
                            let header = u.isEmpty ? "\(p.name) ()" : "\(p.name) (\(u))"
                            snap[header] = v
                        }
                    }
                    for (k, v) in calcSnap.valuesByName {
                        snap[k] = v
                    }
                    telemetryRecorder.record(
                        values: snap,
                        latitude: gpsEnabled ? gpsManager.latestCoordinate?.latitude : nil,
                        longitude: gpsEnabled ? gpsManager.latestCoordinate?.longitude : nil,
                        altitudeMeters: gpsEnabled ? gpsManager.latestAltitudeMeters : nil,
                        gpsSpeedKmh: gpsEnabled ? gpsManager.latestSpeedKmh : nil,
                        at: now
                    )
                    recordedSampleCount = telemetryRecorder.samples.count
                }

                // Watchdog: a cycle where every request lane came back empty
                // means the adapter link is likely wedged (BLE stall) or the
                // car's OBD port is unplugged. Reconnect after enough dead
                // cycles, with a cooldown so an unplugged car can't flap.
                if fastStdVals.isEmpty && secondaryStdVals.isEmpty && batch.isEmpty {
                    consecutiveDeadCycles += 1
                } else {
                    consecutiveDeadCycles = 0
                }
                if consecutiveDeadCycles >= 5,
                   Date().timeIntervalSince(lastWatchdogReconnect) > 120 {
                    lastWatchdogReconnect = Date()
                    consecutiveDeadCycles = 0
                    AppLogger.shared.warn(.app,
                        "Watchdog: adapter unresponsive for 5 cycles — forcing reconnect")
                    disconnect()
                    connectSelectedAdapter()
                    return
                }

                // Only sleep the remainder needed to reach the target interval.
                // If the cycle already took longer, go immediately — no dead wait.
                let targetMs = max(0, settings.pollingIntervalMs - cycleMs)
                if targetMs > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(targetMs) * 1_000_000)
                }
            }
        }
    }

    private func pollInterval(for tier: RequestTier, policy: RequestSchedulePolicy?, tier2: Int,
                              tier3: Int, tieringEnabled: Bool) -> Int {
        guard tieringEnabled else { return 1 }
        guard tier != .fast else { return 1 }
        let configured = tier == .normal ? tier2 : tier3
        return max(1, max(configured, policy?.intervalTicks ?? configured))
    }

    private func appendHistory(_ arr: inout [Double], value: Double) {
        arr.append(value)
        if arr.count > 60 {
            arr.removeFirst(arr.count - 60)
        }
    }

    private func appendSensorHistory(key: String, value: Double) {
        var arr = sensorHistories[key] ?? []
        arr.append(value)
        if arr.count > 60 {
            arr.removeFirst(arr.count - 60)
        }
        sensorHistories[key] = arr
    }

    var recordedRouteCoordinates: [CLLocationCoordinate2D] {
        telemetryRecorder.routePoints.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
    }

    func toggleGPS(_ enabled: Bool) {
        gpsEnabled = enabled
        updateSettings { $0.gpsTrackingEnabled = enabled }
        gpsManager.setEnabled(enabled)
    }

    func toggleBackgroundLogging(_ enabled: Bool) {
        updateSettings { $0.backgroundLoggingEnabled = enabled }
        gpsManager.setBackgroundLogging(enabled)
    }

    func startTrip() {
        if settings.gpsTrackingEnabled && !gpsManager.isEnabled {
            gpsManager.setEnabled(true)
        }
        activeTrip.start(at: Date(), startPlace: "Point A")
        if let coord = gpsManager.latestCoordinate {
            Task {
                if let name = await gpsManager.reverseGeocode(coord) {
                    activeTrip.setPlaces(start: name)
                }
            }
        }
    }

    func finishAndSaveTrip() {
        guard activeTrip.isActive else { return }
        let lastCoord = gpsManager.latestCoordinate
        let price = calculatedEngine.fuelPricePerLiter
        guard let record = activeTrip.finish(at: Date(), fuelPricePerLiter: price) else { return }
        if record.distanceKm >= 0.05 || record.durationSeconds >= 10 {
            savedTrips = TripLogbookStore.append(record)
            if let coord = lastCoord {
                Task {
                    if let endName = await gpsManager.reverseGeocode(coord) {
                        var updated = savedTrips
                        if let idx = updated.firstIndex(where: { $0.id == record.id }) {
                            let r = updated[idx]
                            updated[idx] = TripRecord(
                                id: r.id, startTime: r.startTime, endTime: r.endTime,
                                startPlace: r.startPlace, endPlace: endName,
                                distanceKm: r.distanceKm, maxSpeedKmh: r.maxSpeedKmh, avgSpeedKmh: r.avgSpeedKmh,
                                drivingSeconds: r.drivingSeconds, idleSeconds: r.idleSeconds, stopsCount: r.stopsCount,
                                fuelUsedLiters: r.fuelUsedLiters, fuelCost: r.fuelCost,
                                maxRPM: r.maxRPM, maxBoostPsi: r.maxBoostPsi,
                                maxCoolantC: r.maxCoolantC, maxOilTempC: r.maxOilTempC,
                                elevationGainMeters: r.elevationGainMeters,
                                harshBrakingCount: r.harshBrakingCount, rapidAccelCount: r.rapidAccelCount,
                                routePoints: r.routePoints,
                                telemetryPoints: r.telemetryPoints
                            )
                            TripLogbookStore.save(updated)
                            savedTrips = updated
                        }
                    }
                }
            }
        }
    }

    var effectiveOdometerKm: Double {
        if let firstFuel = fuelLogs.first, firstFuel.odometerKm > 0 {
            return max(manualOdometerKm, firstFuel.odometerKm)
        }
        return manualOdometerKm > 0 ? manualOdometerKm : 15000
    }

    func updateManualOdometer(_ km: Double) {
        manualOdometerKm = km
        UserDefaults.standard.set(km, forKey: "CarOBD.ManualOdometerKm")
    }

    func addFuelLog(_ record: FuelFillUpRecord) {
        fuelLogs = FuelLogStore.append(record)
        if record.odometerKm > manualOdometerKm {
            updateManualOdometer(record.odometerKm)
        }
    }

    func deleteFuelLog(id: UUID) {
        fuelLogs = FuelLogStore.delete(id: id)
    }

    func addMaintenanceItem(_ item: MaintenanceItem) {
        maintenanceItems.insert(item, at: 0)
        MaintenanceStore.save(maintenanceItems)
    }

    func completeMaintenanceItem(id: UUID, odometerKm: Double, cost: Double = 0, notes: String = "") {
        guard let idx = maintenanceItems.firstIndex(where: { $0.id == id }) else { return }
        maintenanceItems[idx].isCompleted = true
        maintenanceItems[idx].completedDate = Date()
        maintenanceItems[idx].completedOdometerKm = odometerKm
        maintenanceItems[idx].cost = cost
        if !notes.isEmpty { maintenanceItems[idx].notes = notes }
        MaintenanceStore.save(maintenanceItems)
    }

    func deleteMaintenanceItem(id: UUID) {
        maintenanceItems.removeAll { $0.id == id }
        MaintenanceStore.save(maintenanceItems)
    }

    func startCSVRecording() {
        telemetryRecorder.start()
        isRecordingCSV = true
        recordedSampleCount = 0
        lastCSVURL = nil
        lastGPXURL = nil
    }

    func stopCSVRecording() {
        telemetryRecorder.stop()
        isRecordingCSV = false
        lastCSVURL = telemetryRecorder.saveTelemetryCSVToDocuments()
        if !telemetryRecorder.routePoints.isEmpty {
            lastGPXURL = telemetryRecorder.saveGPXToDocuments()
        }
    }

    func importTelemetryCSV(from url: URL) -> ImportedTelemetryLog? {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8),
              let log = TelemetryCSVCodec.parse(csvText: text, filename: url.lastPathComponent) else {
            return nil
        }
        importedLogs.insert(log, at: 0)
        return log
    }

    func importDashboardLayout(from url: URL) -> ImportedDashboardResult? {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url),
              let imported = try? DashboardCanvasStore.importDashboardLayout(from: data) else {
            return nil
        }
        DashboardCanvasStore.saveWidgets(imported.widgets)
        return imported.result
    }

    func refreshCodingBackups() {
        codingBackups = CodingBackupStore.load()
    }

    var safetyContext: OBDSafetyContext {
        let speed = (liveValues[0x0D] ?? 0) * settings.speedCorrectionFactor
        let ecmBatt = customPIDs.first(where: { $0.name == "[ECM] Battery voltage" }).flatMap { customValues[$0.id] }
        let voltage = liveValues[0x42] ?? ecmBatt
        return OBDSafetyContext(
            safeReadOnlyMode: settings.safeReadOnlyMode,
            vehicleSpeedKmh: speed,
            batteryVoltage: voltage
        )
    }

    func restoreCodingBackup(_ record: CodingBackupRecord) {
        guard let session = session, !isExecutingService else { return }
        do {
            try OBDSafetyGuard.validateWriteOperation(named: "Restore Backup: \(record.routineName)", context: safetyContext)
        } catch {
            lastServiceResult = error.localizedDescription
            serviceLog.append(error.localizedDescription)
            return
        }
        isExecutingService = true
        serviceLog.append("--- Restoring Backup: \(record.routineName) (\(record.originalHex)) ---")
        Task {
            let res = await CodingBackupStore.restore(record, session: session)
            serviceLog.append(contentsOf: res.log)
            lastServiceResult = res.summary
            isExecutingService = false
        }
    }

    func executeActuator(_ actuator: HyundaiKiaActuator, start: Bool) {
        guard let session = session, !isExecutingService else { return }
        do {
            try OBDSafetyGuard.validateWriteOperation(named: "Actuator: \(actuator.name)", context: safetyContext)
        } catch {
            lastServiceResult = error.localizedDescription
            serviceLog.append(error.localizedDescription)
            return
        }
        isExecutingService = true
        serviceLog.append("--- Actuator: \(actuator.name) (\(start ? "START" : "STOP")) ---")
        Task {
            let res = await VehicleCatalogLoader.executeActuator(
                actuator, start: start, session: session, safetyContext: safetyContext
            )
            serviceLog.append(contentsOf: res.log)
            lastServiceResult = res.summary
            isExecutingService = false
        }
    }

    func togglePolling() {
        if isDashboardPolling { return }
        if pollingTask != nil {
            pollingTask?.cancel()
            pollingTask = nil
            return
        }
        guard isConnected, let session = session else { return }
        pollingTask = Task {
            while !Task.isCancelled {
                let stdToPoll = supportedStandardPIDs.isEmpty
                    ? PIDRegistry.standardPIDs
                    : PIDRegistry.standardPIDs.filter { supportedStandardPIDs.contains($0.id) }
                var nextLiveValues = liveValues
                for pid in stdToPoll {
                    if Task.isCancelled { break }
                    if let bytes = try? await session.queryHexBytes(pid.command, expectedHeaderByte: 0x41),
                       let val = pid.decode(Array(bytes.dropFirst(2))) {
                        nextLiveValues[pid.id] = val
                    }
                }
                liveValues = nextLiveValues
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
    }

    func toggleCustomPolling(ecuFilter: String = "All") {
        if isDashboardPolling { return }
        if customPollingTask != nil {
            customPollingTask?.cancel()
            customPollingTask = nil
            isPollingCustom = false
            return
        }
        isPollingCustom = true
        guard isConnected, let session = session else {
            isPollingCustom = false
            return
        }
        customPollingTask = Task {
            while !Task.isCancelled {
                let targetPIDs = customPIDs.filter { ecuFilter == "All" || $0.ecuCategory == ecuFilter }
                let batch = await session.queryCustomPIDs(targetPIDs)
                var nextCustomValues = customValues
                for (k, v) in batch { nextCustomValues[k] = v }
                customValues = nextCustomValues
                try? await Task.sleep(nanoseconds: 350_000_000)
            }
            isPollingCustom = false
        }
    }

    func pollAllCustomPIDsOnce(ecuFilter: String = "All") {
        guard let session = session else { return }
        Task {
            let targetPIDs = customPIDs.filter { ecuFilter == "All" || $0.ecuCategory == ecuFilter }
            let batch = await session.queryCustomPIDs(targetPIDs)
            for (k, v) in batch {
                customValues[k] = v
            }
        }
    }

    func queryCustomPID(_ pid: CustomPIDDefinition) {
        guard let session = session else { return }
        Task {
            if let val = try? await session.queryCustomPID(pid) {
                customValues[pid.id] = val
            }
        }
    }

    func readDTCs() {
        guard let session = session else { return }
        Task {
            let results = await session.readMultiECUDTCs()
            ecuDTCs = results
            dtcs = results.flatMap(\.dtcs)
        }
    }

    func clearDTCs() {
        guard let session = session else { return }
        do {
            try OBDSafetyGuard.validateWriteOperation(named: "Clear DTCs", context: safetyContext)
        } catch {
            statusText = error.localizedDescription
            return
        }
        Task {
            await session.clearAllECUDTCs(safetyContext: safetyContext)
            ecuDTCs = []
            dtcs = []
        }
    }

    func readFreezeFrame() {
        guard let session = session else { return }
        Task {
            freezeFrameValues = await session.readFreezeFrameValues()
        }
    }

    func readMode06() {
        guard let session = session else { return }
        Task {
            mode06Tests = await session.readMode06Tests()
        }
    }

    func readReadiness() {
        guard let session = session else { return }
        Task {
            readinessReport = await session.readReadinessMonitors()
        }
    }

    func readMode09() {
        guard let session = session else { return }
        Task {
            mode09Info = await session.readMode09VehicleInfo()
        }
    }

    func readServiceState(_ routine: ServiceRoutine) async -> (hex: String, decodedLabel: String?) {
        guard let session = session else { return ("", nil) }
        return await HyundaiKiaServiceEngine.readState(
            for: routine, session: session, safetyContext: safetyContext
        )
    }

    func executeServiceRoutine(_ routine: ServiceRoutine, option: ServiceOption?, customHex: String? = nil) {
        guard let session = session, !isExecutingService else { return }
        if !routine.isReadOnly {
            do {
                try OBDSafetyGuard.validateWriteOperation(named: "Service: \(routine.name)", context: safetyContext)
            } catch {
                lastServiceResult = error.localizedDescription
                serviceLog.append(error.localizedDescription)
                return
            }
        }
        isExecutingService = true
        serviceLog.append("--- Running \(routine.name) ---")
        Task {
            let result = await HyundaiKiaServiceEngine.execute(
                routine: routine,
                option: option,
                customValueHex: customHex,
                session: session,
                safetyContext: safetyContext
            )
            serviceLog.append(contentsOf: result.log)
            lastServiceResult = result.summary
            refreshCodingBackups()
            isExecutingService = false
        }
    }

    func fetchVIN() async {
        guard let session = session else { return }
        if let bytes = try? await session.queryHexBytes("0902", expectedHeaderByte: 0x49),
           let decoded = DTCDecoder.decodeVIN(fromMode09Bytes: bytes) {
            vin = decoded
        }
    }

    func sendTerminalCommand(_ cmd: String) {
        guard let session = session, !cmd.isEmpty else { return }
        do {
            try OBDSafetyGuard.validateRawCommand(cmd, context: safetyContext)
        } catch {
            terminalLog.append("> \(cmd)")
            terminalLog.append(error.localizedDescription)
            return
        }
        terminalLog.append("> \(cmd)")
        Task {
            do {
                let resp = try await session.sendRaw(cmd, safetyContext: safetyContext)
                terminalLog.append(resp)
            } catch {
                terminalLog.append("ERR: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - MCPToolDelegate

    func mcpSnapshot() async -> MCPSnapshot {
        var pidMap: [String: Double] = [:]
        var freshnessMap: [String: String] = [:]
        for pid in PIDRegistry.standardPIDs {
            if let v = liveValues[pid.id] {
                pidMap[pid.name] = v
            }
            let stdKey = "STD_\(String(format: "%02X", pid.id))"
            freshnessMap[pid.name] = obdSnapshot.status(for: stdKey).rawValue
        }
        for pid in customPIDs {
            if let v = customValues[pid.id] {
                pidMap[pid.shortName ?? pid.name] = v
            }
            freshnessMap[pid.shortName ?? pid.name] = obdSnapshot.status(for: "CUST_\(pid.id)").rawValue
        }
        for (k, v) in calculatedSnapshot.valuesByName {
            pidMap[k] = v
            freshnessMap[k] = obdSnapshot.status(for: "CALC_\(k)").rawValue
        }
        for id in customTextValues.keys {
            if let pid = customPIDs.first(where: { $0.id == id }) {
                freshnessMap[pid.shortName ?? pid.name] = obdSnapshot.status(for: "CUST_\(id)").rawValue
            }
        }
        return MCPSnapshot(
            isConnected: isConnected,
            statusText: statusText,
            adapterInfo: adapterInfo,
            vin: vin,
            selectedPack: selectedPack,
            liveValues: pidMap,
            dtcs: dtcs,
            freshness: freshnessMap,
            snapshotGeneration: obdSnapshot.generation,
            textValues: customTextValues.reduce(into: [:]) { result, item in
                if let pid = customPIDs.first(where: { $0.id == item.key }) {
                    result[pid.shortName ?? pid.name] = item.value
                }
            }
        )
    }

    func mcpReadDTCs() async -> [DiagnosticTroubleCode] {
        guard let session = session else { return dtcs }
        if let bytes = try? await session.queryHexBytes("03", expectedHeaderByte: 0x43) {
            let decoded = DTCDecoder.decode(bytes: Array(bytes.dropFirst(2)))
            dtcs = decoded
            return decoded
        }
        return dtcs
    }

    func mcpQueryOBD(_ command: String) async throws -> String {
        guard let session = session else {
            throw OBDTransportError.notConnected
        }
        let strictReadOnly = OBDSafetyContext(safeReadOnlyMode: true, vehicleSpeedKmh: safetyContext.vehicleSpeedKmh, batteryVoltage: safetyContext.batteryVoltage)
        try OBDSafetyGuard.validateRawCommand(command, context: strictReadOnly)
        // Adapter-state commands (ATSH/ATCRA/ATAR/ATFCS*/ATSP/ATAT/ATST/...) sent
        // over MCP change the physical adapter without updating the session's
        // cached header/filter, desyncing app and adapter until the next organic
        // header switch. Only allow read-only AT queries through this path.
        if command.uppercased().hasPrefix("AT") {
            let readOnlyAT: Set<String> = ["ATI", "ATRV", "ATDP", "ATDPN", "ATH", "ATL", "ATE", "ATS", "ATRD"]
            guard readOnlyAT.contains(command.uppercased()) else {
                throw ELM327Error.negativeResponse(
                    "Blocked: '\(command)' changes adapter state and would desync the session. Use the app's ECU/header controls instead."
                )
            }
        }
        let resp = try await session.sendRaw(command, safetyContext: strictReadOnly)
        logEvent("MCP query \(command) -> \(resp.replacingOccurrences(of: "\r", with: "\\r"))")
        return resp
    }

    func mcpGetDiagnostics() async -> [String: Any] {
        let probes = ecuProbeResults.map { res -> [String: Any] in
            [
                "header": res.header,
                "name": res.ecuName,
                "responded": res.responded,
                "summary": res.summary
            ]
        }
        let supportedHex = supportedStandardPIDs.sorted().map { String(format: "%02X", $0) }
        let freeze = freezeFrameValues.map { ["pid": $0.pid.name, "value": $0.value, "unit": $0.pid.unit] }
        let m06 = mode06Tests.map { ["label": $0.label, "value": $0.rawValue, "passed": $0.passed] }
        return [
            "session_profile": session?.profile.id ?? "",
            "session_transport": session?.profile.adapter.displayName ?? "",
            "priority_poll_ms": lastPriorityPollMs,
            "priority_update_interval_ms": lastPriorityUpdateIntervalMs,
            "full_poll_cycle_ms": lastPollCycleMs,
            "ecu_discovery_complete": isECUDiscoveryComplete,
            "snapshot_generation": obdSnapshot.generation,
            "snapshot_stale_values": obdSnapshot.values.keys.filter { obdSnapshot.status(for: $0) == .stale },
            "snapshot_unavailable_values": obdSnapshot.statuses.filter { $0.value == .unavailable }.map(\.key),
            "snapshot_error_values": obdSnapshot.statuses.filter { $0.value == .error }.map(\.key),
            "ecu_probes": probes,
            "supported_mode01_pids": supportedHex,
            "supported_mode01_count": supportedHex.count,
            "freeze_frame": freeze,
            "mode06_count": m06.count,
            "mode06_failed_count": mode06Tests.filter { !$0.passed }.count,
            "readiness_mil_on": readinessReport?.milOn ?? false,
            "readiness_dtc_count": readinessReport?.dtcCount ?? 0,
            "mode09_vin": mode09Info?.vin ?? vin,
            "mode09_cal_ids": mode09Info?.calibrationIDs ?? []
        ]
    }

    func mcpGetLogs(limit: Int) async -> [String: Any] {
        let termTail = Array(terminalLog.suffix(limit))
        let svcTail = Array(serviceLog.suffix(limit))
        let importedSummary = importedLogs.map { log -> [String: Any] in
            [
                "filename": log.filename,
                "rows": log.samples.count,
                "sensors": log.columns.count,
                "duration_sec": Int(log.durationSeconds)
            ]
        }
        let appTail = AppLogger.shared.recent(limit: limit)
        let traceTail = session?.traceRecorder.recent(limit: limit).map { entry -> [String: Any] in
            [
                "timestamp": ISO8601DateFormatter().string(from: entry.timestamp),
                "profile": entry.profileID,
                "transport": entry.transport,
                "header": entry.header,
                "command": entry.command,
                "response": entry.response,
                "decoder": entry.decoder ?? "",
                "value": entry.value as Any? ?? NSNull(),
                "freshness": entry.freshness?.rawValue ?? "unknown"
            ]
        } ?? []
        return [
            "app_log": appTail,
            "session_trace": traceTail,
            "snapshot_generation": obdSnapshot.generation,
            "snapshot_committed_at": ISO8601DateFormatter().string(from: obdSnapshot.committedAt),
            "snapshot_value_count": obdSnapshot.values.count,
            "log_stats": AppLogger.shared.stats(),
            "terminal_log": termTail,
            "service_log": svcTail,
            "ui_layout": uiLayoutInfo,
            "is_recording_csv": isRecordingCSV,
            "recorded_sample_count": recordedSampleCount,
            "last_csv_file": lastCSVURL?.lastPathComponent ?? "",
            "last_gpx_file": lastGPXURL?.lastPathComponent ?? "",
            "imported_logs": importedSummary,
            "coding_backups_count": codingBackups.count
        ]
    }

    func mcpRunHealthCheck() async -> [String: Any] {
        var checks: [[String: Any]] = []
        var recs: [String] = []

        checks.append([
            "name": "Adapter Connection",
            "status": isConnected ? "pass" : "fail",
            "detail": isConnected ? "\(statusText) (\(adapterInfo))" : "Not connected"
        ])
        if !isConnected {
            recs.append("Connect BLE or Wi-Fi ELM327 adapter in the Connect tab.")
        }

        checks.append([
            "name": "Zero-Risk Safety Guard",
            "status": settings.safeReadOnlyMode ? "pass" : "warn",
            "detail": "safeReadOnlyMode=\(settings.safeReadOnlyMode), speed=\(String(format: "%.1f", safetyContext.vehicleSpeedKmh)) km/h, voltage=\(safetyContext.batteryVoltage.map { String(format: "%.2fV", $0) } ?? "unknown")"
        ])

        let cycleStatus = !isDashboardPolling ? "warn" : (lastPriorityPollMs <= 250 && lastPriorityUpdateIntervalMs <= 350 ? "pass" : "warn")
        checks.append([
            "name": "Polling & Latency",
            "status": cycleStatus,
            "detail": "polling=\(isDashboardPolling), priority_response_ms=\(lastPriorityPollMs), priority_interval_ms=\(lastPriorityUpdateIntervalMs), full_cycle_ms=\(lastPollCycleMs), profile=\(settings.elmSpeedProfile.rawValue), batchMode01=\(settings.batchMode01)"
        ])
        if isDashboardPolling && (lastPriorityPollMs > 300 || lastPriorityUpdateIntervalMs > 350) && settings.elmSpeedProfile != .turbo {
            recs.append("Fast sensor response was \(lastPriorityPollMs)ms with \(lastPriorityUpdateIntervalMs)ms between updates; check adapter timing and background request load.")
        }
        if isDashboardPolling && lastPollCycleMs > 600 && lastPriorityPollMs <= 300 {
            recs.append("Fast sensors update in \(lastPriorityPollMs)ms; the full \(lastPollCycleMs)ms cycle includes slower custom PID requests.")
        }

        checks.append([
            "name": "Standard Mode 01 PIDs",
            "status": supportedStandardPIDs.isEmpty ? "warn" : "pass",
            "detail": "\(supportedStandardPIDs.count) supported / \(PIDRegistry.standardPIDs.count) registered"
        ])
        if isConnected && supportedStandardPIDs.isEmpty {
            recs.append("Run scan_pids via carobd_control_monitoring to discover all supported Mode 01 PIDs on this ECU.")
        }

        checks.append([
            "name": "Hyundai i20 Custom PIDs",
            "status": customValues.isEmpty ? "warn" : "pass",
            "detail": "\(customValues.count) live / \(customPIDs.count) loaded"
        ])

        let respondedECUs = ecuProbeResults.filter { $0.responded }.map { $0.header }
        checks.append([
            "name": "ECU Probe Coverage",
            "status": respondedECUs.isEmpty ? "warn" : "pass",
            "detail": respondedECUs.isEmpty ? "Not probed yet" : "Online: \(respondedECUs.joined(separator: ", "))"
        ])

        return [
            "checks": checks,
            "recommendations": recs,
            "ui_layout": uiLayoutInfo,
            "timestamp": ISO8601DateFormatter().string(from: Date())
        ]
    }

    func mcpControlMonitoring(action: String, value: String?) async -> [String: Any] {
        switch action.lowercased() {
        case "start_polling":
            guard isConnected, session != nil else {
                dashboardPollingGeneration += 1
                dashboardPollingTask?.cancel()
                dashboardPollingTask = nil
                isDashboardPolling = false
                return ["ok": false, "is_polling": false, "error": "Adapter is not connected"]
            }
            if !isDashboardPolling { toggleDashboardPolling() }
            return ["ok": isDashboardPolling, "is_polling": isDashboardPolling]
        case "stop_polling":
            dashboardPollingGeneration += 1
            dashboardPollingTask?.cancel()
            dashboardPollingTask = nil
            let wasPolling = isDashboardPolling
            isDashboardPolling = false
            if wasPolling { logEvent("Dashboard polling stopped") }
            return ["ok": true, "is_polling": isDashboardPolling]
        case "start_recording":
            if !isRecordingCSV { startCSVRecording() }
            return ["ok": true, "is_recording_csv": isRecordingCSV]
        case "stop_recording":
            if isRecordingCSV { stopCSVRecording() }
            return ["ok": true, "is_recording_csv": isRecordingCSV, "saved_file": lastCSVURL?.lastPathComponent ?? ""]
        case "scan_pids", "probe_ecus":
            scanSupportedPIDsAndECUs()
            return ["ok": true, "started": "scanSupportedPIDsAndECUs"]
        case "set_speed_profile":
            guard let v = value?.lowercased() else {
                return ["ok": false, "error": "Missing value (normal|fast|turbo)"]
            }
            let profile: ELMSpeedProfile
            switch v {
            case "normal": profile = .normal
            case "fast": profile = .fast
            case "turbo": profile = .turbo
            default: return ["ok": false, "error": "Unknown profile: \(v)"]
            }
            updateSettings { $0.elmSpeedProfile = profile }
            return ["ok": true, "elm_speed_profile": profile.rawValue]
        default:
            return ["ok": false, "error": "Unknown action: \(action)"]
        }
    }

    // MARK: - Track Drive Timer (Engine-Gated, Single-Tap Pause, Long-Press Reset)

    var isEngineRunning: Bool {
        isConnected && (liveValues[0x0C] ?? 0) > 0
    }

    func updateDriveTimerForEngineState(at now: Date = Date(), forceStop: Bool = false) {
        let shouldRun = !forceStop && isEngineRunning && !driveTimerUserPaused
        if shouldRun {
            if driveTimerSegmentStart == nil {
                driveTimerSegmentStart = now
            }
        } else if let start = driveTimerSegmentStart {
            driveTimerAccumulated += max(0, now.timeIntervalSince(start))
            driveTimerSegmentStart = nil
        }
    }

    func currentDriveTimerElapsed(at now: Date = Date()) -> TimeInterval {
        if let start = driveTimerSegmentStart {
            return driveTimerAccumulated + max(0, now.timeIntervalSince(start))
        }
        return driveTimerAccumulated
    }

    func toggleDriveTimerPause() {
        let now = Date()
        driveTimerUserPaused.toggle()
        updateDriveTimerForEngineState(at: now)
    }

    func resetDriveTimer() {
        driveTimerAccumulated = 0
        driveTimerSegmentStart = nil
        driveTimerUserPaused = false
        updateDriveTimerForEngineState(at: Date())
    }
}
