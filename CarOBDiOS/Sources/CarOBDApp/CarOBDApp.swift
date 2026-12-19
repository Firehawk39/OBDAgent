import SwiftUI
import UIKit
import CoreBluetooth
import CarOBDCore
import CoreLocation

@main
struct CarOBDApp: App {
    @StateObject private var store = OBDViewModel()

    init() {
        let light = UserDefaults.standard.bool(forKey: "CarOBD.LightTheme")
        let idx = AccentColorPreset.savedAccentIndex
        Self.applyNavBarAppearance(light: light, accentIndex: idx)
    }

    static func applyNavBarAppearance(light: Bool, accentIndex: Int = AccentColorPreset.savedAccentIndex) {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        let accentUI = (AccentColorPreset(rawValue: accentIndex) ?? .hyundaiNBlue).uiColor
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

        // Update already-mounted windows & navigation bars immediately so
        // light/dark switches don't leave existing tab nav bars stuck.
        DispatchQueue.main.async {
            for scene in UIApplication.shared.connectedScenes {
                guard let windowScene = scene as? UIWindowScene else { continue }
                for window in windowScene.windows {
                    window.overrideUserInterfaceStyle = light ? .light : .dark
                    applyAppearanceRecursively(in: window, appearance: appearance, tintColor: accentUI)
                }
            }
        }
    }

    private static func applyAppearanceRecursively(in view: UIView, appearance: UINavigationBarAppearance, tintColor: UIColor) {
        if let navBar = view as? UINavigationBar {
            navBar.tintColor = tintColor
            navBar.standardAppearance = appearance
            navBar.scrollEdgeAppearance = appearance
            navBar.compactAppearance = appearance
            navBar.setNeedsLayout()
        }
        for subview in view.subviews {
            applyAppearanceRecursively(in: subview, appearance: appearance, tintColor: tintColor)
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environment(\.carobdThemeStamp, store.accentIndex + (store.useLightTheme ? 100 : 0))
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
    /// Deterministic connect checklist. `isConnecting` remains the coarse gate
    /// used by existing buttons; this drives the staged progress UI.
    @Published private(set) var connectionStage: ConnectionStage = .idle
    @Published var isDemoMode = false
    @Published var statusText = "Disconnected"
    // Phase 2 resilience: re-linking state surfaced in UI + diagnostics.
    @Published var isRelinking = false
    @Published var relinkAttempts = 0
    @Published var relinkReason = ""
    @Published var relinkBackoffMs = 0
    @Published var linkFailureKind: LinkFailureKind = .none
    @Published var lastDisconnectReason = ""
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
    @Published var accentIndex: Int = AccentColorPreset.savedAccentIndex {
        didSet {
            CSTheme.accentIndex = accentIndex
        }
    }
    /// Raw telemetry, written at poll rate. Not published: internal consumers
    /// (trip computer, calculated engine, CSV recording, MCP) read it directly.
    var liveValues: [UInt8: Double] = [:]
    var customValues: [String: Double] = [:]
    /// Throttled UI snapshots (≤10 Hz). Views read these so the dashboard is
    /// not invalidated on every poll. Numeric text updates from here and is
    /// never animated.
    private(set) var uiLiveValues: [UInt8: Double] = [:]
    private(set) var uiCustomValues: [String: Double] = [:]
    private var readoutGate = ReadoutGate(minInterval: 0.1)
    /// Readout diagnostics (not published — read through MCP on demand).
    private var lastUiPublishAt: Date?
    private(set) var uiPublishIntervalMs = 0
    private(set) var uiPublishDropped = 0
    @Published var customTextValues: [String: String] = [:]
    /// Internal only. MCP/logging read it directly; it is not a view source,
    /// so it must not invalidate the dashboard on every poll cycle.
    private(set) var obdSnapshot: OBDDataSnapshot = .empty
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

    /// Decoupled store for high-frequency live telemetry (UI readouts).
    /// Views observe this instead of `OBDViewModel` to prevent root-level
    /// invalidations on every OBD poll cycle.
    public let liveStore = LiveReadoutStore()

    @Published var settings: AppSettings = AppSettingsStore.load()
    @Published var codingBackups: [CodingBackupRecord] = CodingBackupStore.load()
    @Published var actuators: [HyundaiKiaActuator] = []
    @Published var supportedStandardPIDs: Set<UInt8> = []
    @Published var ecuProbeResults: [ECUProbeResult] = []
    @Published var isECUDiscoveryComplete = false
    // Raw internal state. Views read it on the ≤10 Hz `uiLiveValues` flush,
    // so it must not publish per poll cycle (that would invalidate the whole
    // dashboard at link rate and defeat the readout coalescer).
    var tripComputer = TripComputer()
    var accelTimer = AccelerationTimer()
    @Published var isRecordingCSV = false
    var recordedSampleCount = 0
    @Published var lastCSVURL: URL?
    @Published var lastGPXURL: URL?
    @Published var gpsEnabled = false
    @Published var isDashboardPolling = false
    // Cycle timings are diagnostics, not animation state. Keeping them
    // non-published means each poll cycle does not invalidate the dashboard;
    // the Diagnostics screen refreshes at the 10 Hz readout cadence instead.
    var lastPollCycleMs = 0
    var lastSlowCycleMs = 0
    var lastPriorityPollMs = 0
    var lastPriorityUpdateIntervalMs = 0
    var rpmHistory: [Double] = []
    var speedHistory: [Double] = []
    var boostHistory: [Double] = []
    var coolantHistory: [Double] = []
    var oilTempHistory: [Double] = []
    var throttleHistory: [Double] = []
    var sensorHistories: [String: [Double]] = [:]
    private(set) var uiRpmHistory: [Double] = []
    private(set) var uiSpeedHistory: [Double] = []
    private(set) var uiBoostHistory: [Double] = []
    private(set) var uiCoolantHistory: [Double] = []
    private(set) var uiOilTempHistory: [Double] = []
    private(set) var uiThrottleHistory: [Double] = []
    private(set) var uiSensorHistories: [String: [Double]] = [:]
    var calculatedSnapshot = CalculatedSensorSnapshot()
    @Published var importedLogs: [ImportedTelemetryLog] = []
    var activeTrip = ActiveTripTracker()
    @Published var savedTrips: [TripRecord] = TripLogbookStore.load()
    @Published var fuelLogs: [FuelFillUpRecord] = FuelLogStore.load()
    @Published var maintenanceItems: [MaintenanceItem] = MaintenanceStore.load()
    @Published var manualOdometerKm: Double = UserDefaults.standard.double(forKey: "CarOBD.ManualOdometerKm")

    /// Persisted so the bridge survives a cold start: if the user left it on,
    /// it is restarted automatically on launch (see `init`).
    @Published var mcpEnabled = UserDefaults.standard.bool(forKey: "CarOBD.MCPEnabled")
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
    /// inputs consumed by `CalculatedSensorEngine` (boost needs MAP+baro),
    /// `TripComputer`, and the active-trip tracker. Unsupported fuel-rate and
    /// MAF PIDs are not polled because this engine does not expose them.
    /// Fast-tier PIDs are unioned in at poll time.
    private static let coreStandardPollIDs: Set<UInt8> = [0x05, 0x0F, 0x33, 0x42, 0x44]
    /// Additional actual throttle-position PIDs. Registered for complete
    /// reading, but excluded unless `recordAllSensors` requests full scope.
    /// Displayed `Throttle` + hero source remain accelerator pedal `0x49`.
    private static let optionalThrottlePIDIDs: Set<UInt8> = [0x11, 0x45, 0x47, 0x4C]
    /// Upper bound on fast-lane Mode 01 PIDs (hero + secondary together).
    /// Capped so the fast lane never grows past two ≤3-PID frames — smart
    /// sensor polling previously pushed every cockpit-visible PID in here (up
    /// to 10 → 4 frames), and a timed-out frame then fell back to per-PID
    /// retries, producing the 5–6s cockpit update stalls.
    private static let maxFastLanePIDs = 6
    /// Hero PIDs — the values a driver watches for instant feedback. Polled as
    /// one ≤3-PID frame *every* fast cycle. Order = poll order.
    private static let heroFastPIDIDs: [UInt8] = [0x0C, 0x0D, 0x49] // RPM, speed, accelerator pedal shown as Throttle
    /// Non-hero fast-lane PIDs (the remaining fast tier plus any demanded
    /// sensor) share every Nth cycle, so a large demanded set cannot starve
    /// hero speed/RPM/throttle. Runtime N is `SchedulerTuning.heroSecondaryEveryCycles`.
    /// Actual Hz depends on measured cycle time; verify on the adapter rather
    /// than assuming the hardware ceiling.
    // Runtime scheduler knobs live in `settings.schedulerTuning`.

    func reportSensorDemand(_ demand: SensorPollDemand?) {
        if sensorDemand != demand { sensorDemand = demand }
    }

    let gpsManager = GPSRouteManager()
    private var permissionPrimerCentral: CBCentralManager?
    let calculatedEngine = CalculatedSensorEngine()

    private var session: ELM327Session?
    private var pollingTask: Task<Void, Never>?
    private var customPollingTask: Task<Void, Never>?
    private var dashboardPollingTask: Task<Void, Never>?
    private var slowPollingTask: Task<Void, Never>?
    /// Last time the slow lane produced any OBD value — used by the fast
    /// lane's watchdog to distinguish "fast lane starved" from "link dead".
    private var lastSlowLaneDataAt: Date?
    /// Rolling fast-cycle timings for p50/p95 diagnostics (Phase 0 telemetry).
    private var fastCycleSamples: [Int] = []
    private var dashboardPollingGeneration: Int = 0
    private var connectionGeneration: Int = 0
    private var relinkTask: Task<Void, Never>?
    private var reconnectBackoff = ReconnectBackoff()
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
        // Restore the MCP bridge if the user left it enabled before the last quit.
        if mcpEnabled {
            toggleMCPServer(true)
            AppLogger.shared.info(.app, "MCP bridge restored on launch (\(mcpEndpointText))")
        }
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
        // Remember the user's intent across launches (the server itself is a
        // runtime object and cannot be persisted).
        UserDefaults.standard.set(enabled, forKey: "CarOBD.MCPEnabled")
        #if canImport(Network)
        if enabled {
            let server = mcpServer ?? MCPHttpServer(port: 8766, delegate: self)
            do {
                try server.start()
                mcpServer = server
                mcpEnabled = true
                let ip = MCPHttpServer.localWiFiIPAddress() ?? "<iphone-ip>"
                mcpEndpointText = "http://\(ip):8766/mcp"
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
        CSTheme.isLight = light
        useLightTheme = light
        UserDefaults.standard.set(light, forKey: "CarOBD.LightTheme")
        CarOBDApp.applyNavBarAppearance(light: light, accentIndex: accentIndex)
    }

    func setAccentIndex(_ idx: Int) {
        CSTheme.accentIndex = idx
        accentIndex = idx
        UserDefaults.standard.set(idx, forKey: "CarOBD.AccentIndex")
        CarOBDApp.applyNavBarAppearance(light: useLightTheme, accentIndex: idx)
        // Swap the home-screen icon to match the chosen accent preset.
        let iconName = (AccentColorPreset(rawValue: idx) ?? .hyundaiNBlue).alternateIconName
        let currentIcon = UIApplication.shared.alternateIconName
        let supportsAlt = UIApplication.shared.supportsAlternateIcons
        AppLogger.shared.info(.app, "setAccentIndex(\(idx)) target=\(iconName ?? "primary") current=\(currentIcon ?? "primary") supportsAlt=\(supportsAlt)")
        if !supportsAlt {
            AppLogger.shared.warn(.app, "Alternate app icons not supported by current bundle Info.plist")
        } else if currentIcon != iconName {
            UIApplication.shared.setAlternateIconName(iconName) { error in
                if let error {
                    let nsError = error as NSError
                    let iconsDict = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any]
                    let altDict = iconsDict?["CFBundleAlternateIcons"] as? [String: Any]
                    let targetEntry = iconName.flatMap { altDict?[$0] }
                    let bundleEntries = (try? FileManager.default.contentsOfDirectory(atPath: Bundle.main.bundlePath))?
                        .filter { $0.hasPrefix("AppIcon") || $0 == "Assets.car" }
                        .sorted() ?? []
                    AppLogger.shared.warn(.app, "Alternate app icon \"\(iconName ?? "primary")\" failed [\(nsError.domain) \(nsError.code)]: \(nsError.localizedDescription) | plistEntry=\(String(describing: targetEntry)) | altCount=\(altDict?.count ?? 0) | bundleIcons=\(bundleEntries)")
                } else {
                    AppLogger.shared.info(.app, "Alternate app icon set to \(iconName ?? "primary")")
                }
            }
        }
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

    func connectSelectedAdapter(preserveTelemetry: Bool = false) {
        switch connectionType {
        case .ble:
            connectBLE(deviceID: selectedBLEDeviceID, deviceName: selectedBLEDeviceName, preserveTelemetry: preserveTelemetry)
        case .wifi:
            connectWiFi(host: wifiHost, port: UInt16(wifiPort) ?? 35000, preserveTelemetry: preserveTelemetry)
        }
    }

    func connectMock() {
        isDemoMode = true
        connect(using: MockTransport(dynamicSimulation: true), label: "Demo ELM327")
    }

    func connectBLE(deviceID: UUID? = nil, deviceName: String? = nil, preserveTelemetry: Bool = false) {
        isDemoMode = false
        let targetID = deviceID ?? selectedBLEDeviceID
        let label = (deviceName?.isEmpty == false ? deviceName! : (selectedBLEDeviceName.isEmpty ? "BLE Adapter" : selectedBLEDeviceName))
        #if canImport(CoreBluetooth)
        let ble = BLETransport(targetPeripheralUUID: targetID)
        // Adapter pulled / out of range / powered off → schedule a re-link
        // with backoff instead of leaving the session disconnected.
        ble.onUnexpectedDisconnect = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard self.isConnected || self.isConnecting || self.session != nil else { return }
                self.scheduleRelink(reason: "BLE link lost — adapter disconnected", preserveTelemetry: true)
            }
        }
        connect(using: ble, label: label, preserveTelemetry: preserveTelemetry)
        #endif
    }

    func connectWiFi(host: String = "192.168.0.10", port: UInt16 = 35000, preserveTelemetry: Bool = false) {
        isDemoMode = false
        saveWiFiEndpoint(host: host, port: String(port))
        #if canImport(Network)
        if let transport = try? WiFiTransport(host: host, port: port) {
            transport.onUnexpectedDisconnect = { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    guard self.isConnected || self.isConnecting || self.session != nil else { return }
                    self.scheduleRelink(reason: "Wi-Fi link lost", preserveTelemetry: true)
                }
            }
            connect(using: transport, label: "Wi-Fi \(host):\(port)", preserveTelemetry: preserveTelemetry)
        }
        #endif
    }

    private func connect(using transport: OBDTransport, label: String, preserveTelemetry: Bool = false) {
        connectionGeneration += 1
        let connectGeneration = connectionGeneration
        relinkTask?.cancel()   // retry path clears this before calling connect
        relinkTask = nil
        pollingTask?.cancel()
        pollingTask = nil
        customPollingTask?.cancel()
        customPollingTask = nil
        isPollingCustom = false
        dashboardPollingGeneration += 1
        dashboardPollingTask?.cancel()
        dashboardPollingTask = nil
        slowPollingTask?.cancel()
        slowPollingTask = nil
        isDashboardPolling = false
        lastPriorityPollMs = 0
        lastPriorityUpdateIntervalMs = 0
        lastPriorityUpdateAt = nil
        lastSlowLaneDataAt = nil
        lastSlowCycleMs = 0
        fastCycleSamples = []
        isECUDiscoveryComplete = false
        ecuProbeResults = []
        isConnecting = true
        connectionStage = .bluetoothConnecting
        if !preserveTelemetry { clearTelemetryState() }
        statusText = isRelinking ? "Re-linking (\(label))…" : "Connecting to ELM (\(label))..."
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
            id: "hyundai.i20.bi3.\(adapterProfile.kind.rawValue)",
            displayName: "Hyundai i20 BI3",
            adapter: adapterProfile,
            polling: PollingPolicy(
                testerPresentCommand: "3E00",
                testerPresentHeader: "7E0",
                testerPresentIntervalSeconds: 2.0
            )
        )
        let newSession = ELM327Session(transport: transport, profile: sessionProfile)
        self.session = newSession
        Task {
            do {
                adapterInfo = try await newSession.initialize()
                guard connectionGeneration == connectGeneration else { return }
                isConnected = true
                isRelinking = false
                relinkAttempts = 0
                relinkReason = ""
                relinkBackoffMs = 0
                linkFailureKind = .none
                reconnectBackoff.reset()
                relinkTask = nil
                // A vehicle's supported-PID set is effectively static. Use the
                // cached set for instant first paint, then refresh the scan in
                // the background — a stale cache or different vehicle self-corrects.
                let cachedPIDs = Self.loadCachedSupportedPIDs()
                if cachedPIDs.isEmpty {
                    connectionStage = .pidScan(progress: 0)
                    statusText = "ELM Connected (\(adapterInfo)) • Scanning supported PIDs..."
                    supportedStandardPIDs = await newSession.scanSupportedMode01PIDs()
                    connectionStage = .pidScan(progress: 1)
                    Self.saveCachedSupportedPIDs(supportedStandardPIDs)
                } else {
                    connectionStage = .pidCacheHit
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
                connectionStage = .ecuProbe
                ecuProbeResults = await newSession.probeECUs()
                guard connectionGeneration == connectGeneration else { return }
                isECUDiscoveryComplete = true
                connectionStage = .vinFetch
                await fetchVIN()
                guard connectionGeneration == connectGeneration else { return }
                let onlineECUs = ecuProbeResults.filter { $0.responded }.count
                connectionStage = .live
                statusText = "Connected • \(supportedStandardPIDs.count) PIDs • \(onlineECUs) ECUs"
                flushReadouts(force: true)
                logEvent("connect(\(label)) success: \(statusText)")
            } catch {
                guard connectionGeneration == connectGeneration else { return }
                isConnecting = false
                isConnected = false
                isDemoMode = false
                let message = error.localizedDescription
                let failedStage = connectionStage.stepName
                let failedStep = connectionStage.activeStep
                connectionStage = .failed(stage: failedStage, step: failedStep, message: message)
                statusText = isRelinking ? "Re-link failed: \(message)" : "Error: \(message)"
                lastDisconnectReason = message
                linkFailureKind = .transportDead
                logEvent("connect(\(label)) failed: \(message)")
                if isRelinking {
                    let reason = relinkReason.isEmpty ? message : relinkReason
                    scheduleRelink(reason: reason, preserveTelemetry: true)
                }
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

        // Clear the published readout snapshot in the same pass so a
        // disconnect never leaves a stale gauge on screen.
        readoutGate.reset()
        lastUiPublishAt = nil
        uiPublishIntervalMs = 0
        uiPublishDropped = 0
        uiLiveValues = [:]
        uiCustomValues = [:]
        uiRpmHistory = []
        uiSpeedHistory = []
        uiBoostHistory = []
        uiCoolantHistory = []
        uiOilTempHistory = []
        uiThrottleHistory = []
        uiSensorHistories = [:]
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

    /// Schedules an automatic re-connect after a link failure, preserving
    /// last-known telemetry (gauges hold their last reading, marked stale,
    /// and snap back on the first good cycle) instead of blanking out.
    /// Retries back off exponentially (5s, 10s, 20s, … capped at 300s).
    func scheduleRelink(reason: String, preserveTelemetry: Bool = true) {
        if isRelinking && relinkTask != nil && !isConnected && !isConnecting {
            // A retry is already pending; don't schedule a second one or
            // double-count backoff. Just update the reported reason.
            if !reason.isEmpty {
                relinkReason = reason
                lastDisconnectReason = reason
            }
            return
        }

        relinkTask?.cancel()
        relinkTask = nil

        if reconnectBackoff.attempts >= 5 {
            isRelinking = false
            relinkAttempts = 0
            reconnectBackoff.reset()
            disconnect(preserveTelemetry: preserveTelemetry, keepRelinking: false)
            statusText = "Disconnected (max 5 retries)"
            lastDisconnectReason = "Adapter unreachable after 5 reconnect attempts"
            logEvent("Stopped auto-reconnect after 5 attempts", level: .warn)
            return
        }

        isRelinking = true
        if !reason.isEmpty { relinkReason = reason }
        lastDisconnectReason = relinkReason
        if linkFailureKind == .none { linkFailureKind = .transportDead }

        let delay = reconnectBackoff.nextDelaySeconds()
        relinkAttempts = reconnectBackoff.attempts
        relinkBackoffMs = Int(delay * 1000)
        let attempt = relinkAttempts
        connectionStage = .relinking(attempt: attempt)

        AppLogger.shared.warn(.app,
            "Re-linking adapter (attempt \(attempt), retry in \(relinkBackoffMs)ms): \(relinkReason)")
        logEvent("Re-link scheduled (attempt \(attempt)): \(relinkReason)", level: .warn)

        disconnect(preserveTelemetry: preserveTelemetry, keepRelinking: true)

        // disconnect() rewrites status; restore the re-linking presentation.
        isRelinking = true
        statusText = "Re-linking… (attempt \(attempt))"

        let sleepNs = UInt64(max(0, delay) * 1_000_000_000)
        relinkTask = Task { [weak self] in
            if sleepNs > 0 { try? await Task.sleep(nanoseconds: sleepNs) }
            guard let self, !Task.isCancelled else { return }
            self.relinkTask = nil
            if !self.isConnected && !self.isConnecting {
                self.connectSelectedAdapter(preserveTelemetry: preserveTelemetry)
            }
        }
    }

    func disconnect(preserveTelemetry: Bool = false, keepRelinking: Bool = false) {
        connectionGeneration += 1
        pollingTask?.cancel()
        pollingTask = nil
        customPollingTask?.cancel()
        customPollingTask = nil
        dashboardPollingTask?.cancel()
        dashboardPollingTask = nil
        slowPollingTask?.cancel()
        slowPollingTask = nil
        isPollingCustom = false
        isDashboardPolling = false
        isECUDiscoveryComplete = false
        isConnecting = false
        isDemoMode = false
        if !keepRelinking {
            relinkTask?.cancel()
            relinkTask = nil
            isRelinking = false
            relinkAttempts = 0
            relinkReason = ""
            relinkBackoffMs = 0
            linkFailureKind = .none
            lastDisconnectReason = ""
            reconnectBackoff.reset()
        }
        if isRecordingCSV { stopCSVRecording() }
        if activeTrip.isActive { finishAndSaveTrip() }
        let sessionToDisconnect = session
        session = nil
        isConnected = false
        adapterInfo = ""
        statusText = "Disconnected"
        if !keepRelinking {
            connectionStage = .idle
            if !activeTrip.isActive && !isRecordingCSV && gpsManager.isEnabled {
                gpsManager.setEnabled(false)
            }
        }
        if !preserveTelemetry { clearTelemetryState() }
        Task {
            await sessionToDisconnect?.disconnect()
            // A fast reconnect may already own the view model. Do not let the
            // old disconnect completion overwrite the new connection state.
            if self.session == nil && !self.isConnected {
                isConnected = false
                adapterInfo = ""
                if !keepRelinking && !isRelinking { statusText = "Disconnected" }
            }
        }
    }

    func toggleDashboardPolling() {
        if isDashboardPolling {
            dashboardPollingGeneration += 1
            dashboardPollingTask?.cancel()
            dashboardPollingTask = nil
            slowPollingTask?.cancel()
            slowPollingTask = nil
            isDashboardPolling = false
            logEvent("Dashboard polling stopped")
            return
        }

        // A completed Task can remain stored after a connection failure. Clear it
        // before starting a new generation so reconnecting cannot toggle it off.
        dashboardPollingTask?.cancel()
        dashboardPollingTask = nil
        slowPollingTask?.cancel()
        slowPollingTask = nil
        guard isConnected, let session = session else {
            isDashboardPolling = false
            logEvent("Dashboard polling not started: adapter is disconnected", level: .warn, category: .poll)
            return
        }

        dashboardPollingGeneration += 1
        let generation = dashboardPollingGeneration
        isDashboardPolling = true
        lastSlowLaneDataAt = nil
        lastSlowCycleMs = 0
        fastCycleSamples = []
        logEvent("Dashboard polling started (fast + slow lanes)")
        if !activeTrip.isActive { startTrip() }
        dashboardPollingTask = startFastPollingLane(session: session, generation: generation)
        slowPollingTask = startSlowPollingLane(session: session, generation: generation)
    }

    /// Fast lane: latency-sensitive Mode 01 PIDs on their own task so slower
    /// tier/custom requests can never delay a fast publish. Adaptive backoff
    /// widens the idle interval only when cycles turn pathological, keeping a
    /// degrading clone adapter from spiralling into multi-second cycles.
    private func startFastPollingLane(session: ELM327Session, generation: Int) -> Task<Void, Never> {
        Task { [weak self] in
            guard let self = self else { return }
            await session.applySpeedProfile(self.settings.elmSpeedProfile)
            var cycleIndex = 0
            // Watchdog: cheap ELM327 clones + iOS BLE can wedge into multi-second
            // stalls (measured up to 15s with zero traffic). Reconnect only when
            // the fast lane is empty AND the slow lane has also gone silent —
            // a starved fast lane alone is not proof the link is dead.
            var consecutiveDeadCycles = 0
            var strainedStreak = 0
            var calmStreak = 0
            var backoffMs = 0

            defer {
                // An old task must never clear the state of a newer connection.
                if self.dashboardPollingGeneration == generation {
                    self.dashboardPollingTask = nil
                    self.isDashboardPolling = self.slowPollingTask != nil
                    self.logEvent("Fast polling lane stopped")
                }
            }

            // ── Fast lane timing ────────────────────────────────────────────
            // Two separate budgets keep the dashboard responsive:
            //   • batch timeout: adaptive base ~2× this adapter's p95 batch
            //     latency, clamped to 0.6–2.0s (0.8s until enough samples),
            //     then scaled by `schedulerTuning.fastBatchTimeoutScale`.
            //   • per-PID fallback: `schedulerTuning.fastFallbackRequestTimeoutSeconds`
            //     per missing PID; only PIDs missing from a partial response, or
            //     reads after a failed 3-PID batch, are retried. `.notConnected` /
            //     cancellation stops. `.latency` preempts queued `.bulk`, not in-flight.
            // Slow/custom requests use persisted scheduler timeouts; custom reads
            // do not retry when a short per-request timeout is supplied.

            while !Task.isCancelled {
                let cycleStart = Date()
                let schedulerTuning = settings.schedulerTuning.sanitized()
                cycleIndex += 1
                await session.sendTesterPresentIfDue(at: cycleStart)

                // ── Fast standard OBD-II PIDs ────────────────────────────────
                // Profile fast tier (RPM, speed, MAP, throttle, load, 0x49)
                // plus any standard PID the visible UI demanded — priority
                // preemption bumps chart/gauge sensors into the fast lane.
                let fullSensorScope = !settings.smartSensorPolling || (isRecordingCSV && settings.recordAllSensors)
                let supportedStd = supportedStandardPIDs.isEmpty
                    ? PIDRegistry.standardPIDs
                    : PIDRegistry.standardPIDs.filter { supportedStandardPIDs.contains($0.id) }
                let allStd = supportedStd.filter { fullSensorScope || !Self.optionalThrottlePIDIDs.contains($0.id) }
                let mode01Header = session.profile.ecuProfiles.first(where: {
                    $0.supportedRequests.contains("0100")
                })?.header ?? "7E0"
                // Smart sensor polling: nil demand reads full scope; recorded
                // `recordAllSensors` + `smartSensorPolling` also reads optional
                // supported throttle-position PIDs without changing `Throttle`.
                let pollDemand = (settings.smartSensorPolling && !fullSensorScope) ? sensorDemand : nil
                var fastStandardToPoll = Array(allStd.filter { pid in
                    let requestID = String(format: "STD_%02X", pid.id)
                    return session.profile.schedulePolicy(for: requestID, command: pid.command)?.tier == .fast
                }.prefix(Self.maxFastLanePIDs))
                if let demand = pollDemand {
                    let alreadyFast = Set(fastStandardToPoll.map(\.id))
                    let room = max(0, Self.maxFastLanePIDs - fastStandardToPoll.count)
                    fastStandardToPoll.append(contentsOf: allStd.filter {
                        demand.standardIDs.contains($0.id) && !alreadyFast.contains($0.id)
                    }.prefix(room))
                }

                // ── Hero / secondary split ──────────────────────────────────
                // Hero PIDs go out every cycle as one ≤3-PID frame. The rest
                // (remaining fast tier + demanded sensors) share a slower
                // cadence, so a large demanded set cannot starve the gauges
                // the driver is actually watching.
                var heroToPoll = Array(Self.heroFastPIDIDs.compactMap { id in
                    fastStandardToPoll.first { $0.id == id }
                }.prefix(3))
                // Fallback: if none of the hero IDs are supported/demanded the
                // primary frame must still carry ≤3 real PIDs — an empty primary
                // would look like a dead cycle to the link watchdog.
                if heroToPoll.isEmpty {
                    heroToPoll = Array(fastStandardToPoll.prefix(3))
                }
                let heroIDs = Set(heroToPoll.map(\.id))
                let restToPoll = fastStandardToPoll.filter { !heroIDs.contains($0.id) }

                let baseBatchTimeout = await session.adaptiveBatchTimeoutSeconds
                let batchTimeout = baseBatchTimeout * schedulerTuning.fastBatchTimeoutScale
                var cycleVals = await session.queryMode01Batch(
                    heroToPoll,
                    useBatch: settings.batchMode01,
                    singleFrameHint: settings.singleFrameHint,
                    header: mode01Header,
                    requestTimeoutSeconds: batchTimeout,
                    fallbackTimeoutSeconds: schedulerTuning.fastFallbackRequestTimeoutSeconds,
                    priority: .latency
                )
                guard !Task.isCancelled, dashboardPollingGeneration == generation else { break }
                let priorityUpdateAt = Date()
                var polledThisCycle = heroToPoll
                if !restToPoll.isEmpty && cycleIndex % schedulerTuning.heroSecondaryEveryCycles == 0 {
                    let restVals = await session.queryMode01Batch(
                        restToPoll,
                        useBatch: settings.batchMode01,
                        singleFrameHint: settings.singleFrameHint,
                        header: mode01Header,
                        requestTimeoutSeconds: batchTimeout,
                        fallbackTimeoutSeconds: schedulerTuning.fastFallbackRequestTimeoutSeconds,
                        priority: .latency
                    )
                    guard !Task.isCancelled, dashboardPollingGeneration == generation else { break }
                    cycleVals.merge(restVals) { _, new in new }
                    polledThisCycle.append(contentsOf: restToPoll)
                }
                let fastStdVals = cycleVals
                lastPriorityPollMs = Int(priorityUpdateAt.timeIntervalSince(cycleStart) * 1000)
                if let previousPriorityUpdateAt = lastPriorityUpdateAt {
                    lastPriorityUpdateIntervalMs = Int(priorityUpdateAt.timeIntervalSince(previousPriorityUpdateAt) * 1000)
                }
                lastPriorityUpdateAt = priorityUpdateAt
                var nextLiveValues = liveValues
                for (k, v) in fastStdVals { nextLiveValues[k] = v }
                // PIDs that were polled this cycle but returned no data must
                // not keep showing their last value — drop them so gauges
                // reflect the real link state instead of freezing on stale
                // readings. Only this cycle's polled set is touched, so the
                // secondary PIDs on a skipped cycle keep their prior value.
                for pid in polledThisCycle where fastStdVals[pid.id] == nil {
                    nextLiveValues.removeValue(forKey: pid.id)
                }
                // Publish the latency-sensitive standard OBD values before any
                // slower work begins.
                liveValues = nextLiveValues
                let commitTime = Date()
                let now = commitTime
                for (pid, value) in fastStdVals {
                    let key = PIDRegistry.lookupKeys[pid] ?? "STD_\(String(format: "%02X", pid))"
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
                for pid in polledThisCycle where fastStdVals[pid.id] == nil {
                    snapshotStatuses["STD_\(String(format: "%02X", pid.id))"] = .error
                }
                if !supportedStandardPIDs.isEmpty {
                    for pid in PIDRegistry.standardPIDs where !supportedStandardPIDs.contains(pid.id) {
                        snapshotStatuses["STD_\(String(format: "%02X", pid.id))"] = .unavailable
                    }
                }
                tripComputer.update(
                    speedKmh: (liveValues[0x0D] ?? 0) * settings.speedCorrectionFactor, at: now
                )
                accelTimer.update(speedKmh: (liveValues[0x0D] ?? 0) * settings.speedCorrectionFactor, at: now)
                let calcSnap = calculatedEngine.update(
                    standardValues: liveValues,
                    speedCorrectionFactor: settings.speedCorrectionFactor,
                    gpsSpeedKmh: gpsEnabled ? gpsManager.latestSpeedKmh : nil,
                    gpsAltitudeMeters: gpsEnabled ? gpsManager.latestAltitudeMeters : nil,
                    fuelCalibrationFactor: settings.fuelCalibrationFactor,
                    customValues: customValues,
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
                if let tps = fastStdVals[0x49] { appendHistory(&throttleHistory, value: tps) }
                if let boostPsi = calcSnap.valuesByName["Calculated boost (psi)"] {
                    appendHistory(&boostHistory, value: boostPsi)
                    appendSensorHistory(key: "CALC_BOOST", value: boostPsi)
                }
                for (pidId, value) in fastStdVals {
                    appendSensorHistory(key: "STD_\(String(format: "%02X", pidId))", value: value)
                }
                flushReadouts()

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
                        throttlePct: liveValues[0x49],
                        at: now
                    )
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

                // Watchdog: a fast cycle where every request failed while the
                // slow lane has also been silent means the adapter link is
                // likely wedged (BLE stall) or the car's OBD port is unplugged.
                // Before reconnecting, probe whether the *adapter* itself still
                // answers: adapter responsive + bus silent means the car is
                // unplugged / ignition off, which reconnecting cannot fix.
                if fastStdVals.isEmpty {
                    consecutiveDeadCycles += 1
                } else {
                    consecutiveDeadCycles = 0
                    if linkFailureKind != .none { linkFailureKind = .none }
                }
                let slowLaneSilent = lastSlowLaneDataAt
                    .map { Date().timeIntervalSince($0) > 5 } ?? true
                if consecutiveDeadCycles >= 5 && slowLaneSilent {
                    consecutiveDeadCycles = 0
                    let adapterResponsive = await session.isAdapterResponsive()
                    if adapterResponsive {
                        // Adapter alive, vehicle bus silent — don't flap a
                        // reconnect. Re-check in another few quiet cycles.
                        let wasFlagged = linkFailureKind != .noVehicleData
                        linkFailureKind = .noVehicleData
                        if wasFlagged {
                            AppLogger.shared.info(.app,
                                "Watchdog: adapter responsive but no vehicle data — check ignition / OBD port; not reconnecting")
                        }
                    } else {
                        linkFailureKind = .transportDead
                        scheduleRelink(reason: "Adapter unresponsive", preserveTelemetry: true)
                        return
                    }
                }

                let cycleMs = Int(Date().timeIntervalSince(cycleStart) * 1000)
                lastPollCycleMs = cycleMs
                fastCycleSamples.append(cycleMs)
                if fastCycleSamples.count > 120 {
                    fastCycleSamples.removeFirst(fastCycleSamples.count - 120)
                }

                // Adaptive backpressure: only pathological cycles (degraded
                // link, not merely busy) widen the interval, and only after 3
                // in a row; recover after 5 calm cycles.
                let strainThresholdMs = max(settings.pollingIntervalMs * 3, 900)
                if cycleMs > strainThresholdMs {
                    strainedStreak += 1
                    calmStreak = 0
                    if strainedStreak >= 3 {
                        backoffMs = min(cycleMs + 150, 2500)
                    }
                } else {
                    calmStreak += 1
                    strainedStreak = 0
                    if calmStreak >= 5 { backoffMs = 0 }
                }

                if cycleIndex == 1 || cycleIndex % 25 == 0 || cycleMs > 600 || liveValues[0x0C] == nil {
                    let rpmStr = liveValues[0x0C].map { String(format: "%.0f", $0) } ?? "nil"
                    let level: LogLevel = (liveValues[0x0C] == nil || cycleMs > 800) ? .warn : .debug
                    AppLogger.shared.log(level, .poll,
                        "fast=\(cycleIndex) backoff=\(backoffMs)ms priority=\(lastPriorityPollMs)ms " +
                        "interval=\(lastPriorityUpdateIntervalMs)ms cycle=\(cycleMs)ms " +
                        "std=\(fastStdVals.count)/\(fastStandardToPoll.count) rpm=\(rpmStr)")
                }

                // Only sleep the remainder needed to reach the target interval.
                // If the cycle already took longer, go immediately — no dead wait.
                let targetMs = max(0, max(settings.pollingIntervalMs, backoffMs) - cycleMs)
                if targetMs > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(targetMs) * 1_000_000)
                }
            }
        }
    }

    /// Slow lane: tiered secondary Mode 01 PIDs and custom UDS PID groups on
    /// their own cadence. It never blocks the fast lane — the session actor's
    /// command permit serializes the actual adapter transactions between lanes.
    private func startSlowPollingLane(session: ELM327Session, generation: Int) -> Task<Void, Never> {
        Task { [weak self] in
            guard let self = self else { return }
            // Start on tick 1 so the first cycle contains only fast requests;
            // tick 0 would also make every normal/slow tier due at startup.
            var tick = 1
            var nextStandardRequestTick: [UInt8: Int] = [:]
            var nextCustomRequestTick: [String: Int] = [:]

            defer {
                // An old task must never clear the state of a newer connection.
                if self.dashboardPollingGeneration == generation {
                    self.slowPollingTask = nil
                    self.isDashboardPolling = self.dashboardPollingTask != nil
                    self.logEvent("Slow polling lane stopped")
                }
            }

            // ── Tier definitions ─────────────────────────────────────────────
            // Tier 1 (fast lane):  RPM, speed, MAP/boost, TPS, engine load,
            //                       O2/lambda (0x49) — the 6 that need ~10 Hz,
            //                       plus any UI-demanded standard PIDs.

            // Tier 2 (every tier2Every ticks):  coolant, throttle 2, voltage,
            //                       oil temp (22E001), knock/misfire
            //                       (22E00A, 22E00D), injector pulse width
            //                       (22E002 — primary fuel-rate source) — ~1 Hz.

            // Tier 3 (every tier3Every ticks):  GPF data (22E009),
            //                       GPF differential pressure — ~0.2 Hz.
            // ─────────────────────────────────────────────────────────────────

            while !Task.isCancelled {
                let cycleStart = Date()
                let schedulerTuning = settings.schedulerTuning.sanitized()
                let t2 = max(1, settings.fastSlowTiering ? settings.tier2Every : 1)
                let t3 = max(1, settings.fastSlowTiering ? settings.tier3Every : 1)
                let isTier2 = (tick % t2 == 0)
                let isTier3 = (tick % t3 == 0)

                // ── Secondary standard OBD-II PIDs ────────────────────────────
                let fullSensorScope = !settings.smartSensorPolling || (isRecordingCSV && settings.recordAllSensors)
                let supportedStd = supportedStandardPIDs.isEmpty
                    ? PIDRegistry.standardPIDs
                    : PIDRegistry.standardPIDs.filter { supportedStandardPIDs.contains($0.id) }
                let allStd = supportedStd.filter { fullSensorScope || !Self.optionalThrottlePIDIDs.contains($0.id) }
                let mode01Header = session.profile.ecuProfiles.first(where: {
                    $0.supportedRequests.contains("0100")
                })?.header ?? "7E0"
                let standardRequests = allStd.map { pid in
                    let id = String(format: "STD_%02X", pid.id)
                    let policy = session.profile.schedulePolicy(for: id, command: pid.command)
                    let tier = policy?.tier ?? .normal
                    let interval: Int
                    if pid.id == 0x05 {
                        // Coolant temperature needs slow refresh, but can be tuned
                        // independently from knock/misfire and other tier-2 PIDs.
                        interval = settings.fastSlowTiering ? schedulerTuning.coolantIntervalTicks : 1
                    } else {
                        interval = pollInterval(for: tier, policy: policy, tier2: t2, tier3: t3,
                                                tieringEnabled: settings.fastSlowTiering)
                    }
                    return RequestDefinition(
                        id: id, command: pid.command, header: mode01Header, tier: tier, intervalTicks: interval
                    )
                }
                // The fast lane already covers the profile fast tier plus any
                // UI-demanded standard PIDs — exclude all of it here.
                var fastLaneRequestIDs = Set(standardRequests.filter { $0.tier == .fast }.map(\.id))
                // Smart sensor polling reads visible + core sensors unless
                // `recordAllSensors` requests complete reading + recording.
                let pollDemand = (settings.smartSensorPolling && !fullSensorScope) ? sensorDemand : nil
                if let demand = pollDemand {
                    for pid in allStd where demand.standardIDs.contains(pid.id) {
                        fastLaneRequestIDs.insert(String(format: "STD_%02X", pid.id))
                    }
                }
                // Calculated-sensor/trip inputs stay polled regardless of which
                // page is visible; everything else follows reported demand or full scope.
                let stdPollAllowed = { (id: UInt8) -> Bool in
                    guard let demand = pollDemand else { return true }
                    return Self.coreStandardPollIDs.contains(id) || demand.standardIDs.contains(id)
                }
                for pid in allStd where !fastLaneRequestIDs.contains(String(format: "STD_%02X", pid.id)) {
                    let requestID = String(format: "STD_%02X", pid.id)
                    guard let request = standardRequests.first(where: { $0.id == requestID }) else { continue }
                    if nextStandardRequestTick[pid.id] == nil {
                        let interval = request.intervalTicks
                        nextStandardRequestTick[pid.id] = ((tick + interval - 1) / interval) * interval
                    }
                }
                let dueStandardCandidates = allStd.enumerated().compactMap { index, pid -> (Int, OBDPIDDefinition, Int)? in
                    let requestID = String(format: "STD_%02X", pid.id)
                    guard !fastLaneRequestIDs.contains(requestID), stdPollAllowed(pid.id),
                          let dueTick = nextStandardRequestTick[pid.id], dueTick <= tick else { return nil }
                    return (index, pid, dueTick)
                }.sorted {
                    $0.2 == $1.2 ? $0.0 < $1.0 : $0.2 < $1.2
                }
                let secondaryStandardToPoll = dueStandardCandidates.prefix(schedulerTuning.slowSecondaryLimit).map { $0.1 }
                for pid in secondaryStandardToPoll {
                    let requestID = String(format: "STD_%02X", pid.id)
                    let interval = standardRequests.first(where: { $0.id == requestID })?.intervalTicks ?? 1
                    nextStandardRequestTick[pid.id] = tick + interval
                }

                let secondaryStdVals = await session.queryMode01Batch(
                    secondaryStandardToPoll,
                    useBatch: settings.batchMode01,
                    singleFrameHint: settings.singleFrameHint,
                    header: mode01Header,
                    requestTimeoutSeconds: schedulerTuning.slowRequestTimeoutSeconds,
                    fallbackTimeoutSeconds: schedulerTuning.slowFallbackTimeoutSeconds
                )
                guard !Task.isCancelled, dashboardPollingGeneration == generation else { break }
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
                        case 0x49: appendHistory(&throttleHistory, value: value)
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
                    // UI-demanded custom sensors poll more often than their tier
                    // so a visible chart/gauge stays fresh. They stay in this
                    // lane (not the fast lane) because non-7E0 headers would
                    // thrash the adapter's ATSH/ATFCSH state between requests.
                    let demanded = pollDemand?.customIDs.contains(pid.id) == true
                    let interval = demanded
                        ? schedulerTuning.demandedCustomTickInterval
                        : pollInterval(for: tier, policy: policy, tier2: t2,
                                       tier3: t3, tieringEnabled: settings.fastSlowTiering)
                    let command = pid.command.uppercased()
                    return RequestDefinition(id: pid.id, command: command, header: pid.effectiveHeader,
                                             tier: tier, intervalTicks: interval)
                }
                // Serve one due custom command group per slow tick: the fast
                // lane owns link priority, so custom work trickles in here.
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
                let dueCustomGroupKey = customGroupOrder
                    .filter { (nextCustomRequestTick[$0] ?? Int.max) <= tick }
                    .min {
                        let lhs = nextCustomRequestTick[$0] ?? Int.max
                        let rhs = nextCustomRequestTick[$1] ?? Int.max
                        if lhs == rhs {
                            return (customGroupOrder.firstIndex(of: $0) ?? Int.max)
                                < (customGroupOrder.firstIndex(of: $1) ?? Int.max)
                        }
                        return lhs < rhs
                    }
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
                let batch = await session.queryCustomPIDs(customToPoll, requestTimeoutSeconds: schedulerTuning.customRequestTimeoutSeconds)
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
                if customTextValues != textChanges.current { customTextValues = textChanges.current }

                obdSnapshot = OBDDataSnapshot(
                    generation: generation, committedAt: customCommitTime, values: snapshotValues,
                    textValues: snapshotTextValues, statuses: snapshotStatuses
                )

                if let oilPid = engineOilTempPID(),
                   let oilVal = batch[oilPid.id] {
                    appendHistory(&oilTempHistory, value: oilVal)
                    appendSensorHistory(key: "CUST_\(oilPid.id)", value: oilVal)
                }
                for (custId, val) in batch {
                    appendSensorHistory(key: "CUST_\(custId)", value: val)
                }
                flushReadouts()

                // Tell the fast lane's watchdog this lane is still alive.
                if !secondaryStdVals.isEmpty || !batch.isEmpty || !textChanges.updated.isEmpty {
                    lastSlowLaneDataAt = Date()
                }

                let cycleMs = Int(Date().timeIntervalSince(cycleStart) * 1000)
                lastSlowCycleMs = cycleMs
                tick += 1

                if tick == 2 || tick % 25 == 0 || cycleMs > 900 {
                    AppLogger.shared.debug(.poll,
                        "slow=\(tick) t2=\(isTier2) t3=\(isTier3) cycle=\(cycleMs)ms " +
                        "std=\(secondaryStdVals.count)/\(secondaryStandardToPoll.count) " +
                        "cust=\(batch.count)/\(customToPoll.count)")
                }

                // Only sleep the remainder needed to reach the slow tick
                // interval — the fast lane owns link priority regardless.
                let autoSlowTickMs = max(300, settings.pollingIntervalMs * 2)
                let slowTickMs = schedulerTuning.slowTickMsOverride > 0
                    ? schedulerTuning.slowTickMsOverride
                    : autoSlowTickMs
                let targetMs = max(0, slowTickMs - cycleMs)
                if targetMs > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(targetMs) * 1_000_000)
                }
            }
        }
    }

    private var fastCyclePercentiles: (p50: Int, p95: Int) {
        guard !fastCycleSamples.isEmpty else { return (0, 0) }
        let s = fastCycleSamples.sorted()
        return (s[s.count / 2], s[min(s.count - 1, Int(Double(s.count) * 0.95))])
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

    /// Publishes the coalesced readout snapshot consumed by the dashboard.
    ///
    /// Raw telemetry is written at poll rate; views only see this ≤10 Hz
    /// latest-wins copy. Numeric text is rendered from these values at readout
    /// cadence and never animated. Skipped flushes are counted, never queued.
    private func flushReadouts(force: Bool = false) {
        readoutGate.markPending()
        let now = Date()
        guard readoutGate.shouldEmit(at: now, force: force) else {
            readoutGate.didDrop()
            uiPublishDropped = readoutGate.dropped
            return
        }
        if let lastUiPublishAt {
            uiPublishIntervalMs = Int(now.timeIntervalSince(lastUiPublishAt) * 1000)
        }
        lastUiPublishAt = now
        readoutGate.didEmit(at: now)
        uiPublishDropped = readoutGate.dropped

        if uiLiveValues != liveValues { uiLiveValues = liveValues }
        if uiCustomValues != customValues { uiCustomValues = customValues }
        if uiRpmHistory != rpmHistory { uiRpmHistory = rpmHistory }
        if uiSpeedHistory != speedHistory { uiSpeedHistory = speedHistory }
        if uiBoostHistory != boostHistory { uiBoostHistory = boostHistory }
        if uiCoolantHistory != coolantHistory { uiCoolantHistory = coolantHistory }
        if uiOilTempHistory != oilTempHistory { uiOilTempHistory = oilTempHistory }
        if uiThrottleHistory != throttleHistory { uiThrottleHistory = throttleHistory }
        if uiSensorHistories != sensorHistories { uiSensorHistories = sensorHistories }

        liveStore.update(
            values: uiLiveValues,
            customValues: uiCustomValues,
            customTextValues: customTextValues,
            calculated: calculatedSnapshot,
            histories: uiSensorHistories, // Snapshotting standard histories into the dictionary too
            statuses: snapshotStatuses,
            generation: dashboardPollingGeneration
        )
    }

    var recordedRouteCoordinates: [CLLocationCoordinate2D] {
        telemetryRecorder.routePoints.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
    }

    func requestInitialPermissionsIfNeeded() {
        if gpsEnabled {
            gpsManager.requestAuthorizationIfNeeded()
        }
        if CBCentralManager.authorization == .notDetermined {
            permissionPrimerCentral = CBCentralManager(
                delegate: nil,
                queue: nil,
                options: [CBCentralManagerOptionShowPowerAlertKey: false]
            )
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                self?.permissionPrimerCentral = nil
            }
        }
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
        AppLogger.shared.info(.app, "Trip started (gpsEnabled=\(gpsEnabled), auth=\(gpsManager.authorizationStatus.rawValue), bg=\(settings.backgroundLoggingEnabled))")
        activeTrip.start(at: Date(), startPlace: "Start")
        objectWillChange.send()
        if let coord = gpsManager.latestCoordinate {
            Task {
                if let name = await gpsManager.reverseGeocode(coord) {
                    activeTrip.setPlaces(start: name)
                    objectWillChange.send()
                }
            }
        }
    }

    func finishAndSaveTrip() {
        guard activeTrip.isActive else { return }
        let lastCoord = gpsManager.latestCoordinate
        let price = calculatedEngine.fuelPricePerLiter
        guard let record = activeTrip.finish(at: Date(), fuelPricePerLiter: price) else {
            objectWillChange.send()
            return
        }
        objectWillChange.send()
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
        if !isConnected && !isRelinking && !isRecordingCSV && gpsManager.isEnabled {
            gpsManager.setEnabled(false)
        }
    }

    func deleteTrips(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        savedTrips.removeAll { ids.contains($0.id) }
        TripLogbookStore.save(savedTrips)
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
        if !isConnected && !isRelinking && !activeTrip.isActive && gpsManager.isEnabled {
            gpsManager.setEnabled(false)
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

    func exportTelemetryCSVFileURL() -> URL? {
        if let url = lastCSVURL, FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        let liveCSV = telemetryRecorder.exportCSV()
        if !liveCSV.isEmpty, liveCSV.contains("\n") {
            let url = telemetryRecorder.saveTelemetryCSVToDocuments()
            lastCSVURL = url
            return url
        }
        return nil
    }

    func exportDashboardJSONFileURL() -> URL? {
        let payload: [String: Any] = [
            "format": "carobd-dashboard-v1",
            "exportedAt": ISO8601DateFormatter().string(from: Date()),
            "chartSlots": UserDefaults.standard.stringArray(forKey: "obd.chartSlots") ?? ["rpm", "speed", "boost", "coolant"],
            "accentIndex": accentIndex,
            "useLightTheme": useLightTheme
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) else {
            return nil
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("dashboard.json")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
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
                flushReadouts()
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
                flushReadouts()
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
            flushReadouts()
        }
    }

    func queryCustomPID(_ pid: CustomPIDDefinition) {
        guard let session = session else { return }
        Task {
            if let val = try? await session.queryCustomPID(pid) {
                customValues[pid.id] = val
                flushReadouts()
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

    // MARK: - MCP Scheduler Tuning

    private func mcpSchedulerTuningDictionary(_ tuning: SchedulerTuning) -> [String: Any] {
        [
            "heroSecondaryEveryCycles": tuning.heroSecondaryEveryCycles,
            "fastBatchTimeoutScale": tuning.fastBatchTimeoutScale,
            "fastFallbackRequestTimeoutSeconds": tuning.fastFallbackRequestTimeoutSeconds,
            "slowTickMsOverride": tuning.slowTickMsOverride,
            "slowRequestTimeoutSeconds": tuning.slowRequestTimeoutSeconds,
            "slowFallbackTimeoutSeconds": tuning.slowFallbackTimeoutSeconds,
            "slowSecondaryLimit": tuning.slowSecondaryLimit,
            "customRequestTimeoutSeconds": tuning.customRequestTimeoutSeconds,
            "demandedCustomTickInterval": tuning.demandedCustomTickInterval,
            "coolantIntervalTicks": tuning.coolantIntervalTicks
        ]
    }

    private func mcpAppSchedulerSettingsDictionary(_ settings: AppSettings) -> [String: Any] {
        [
            "pollingIntervalMs": settings.pollingIntervalMs,
            "tier2Every": settings.tier2Every,
            "tier3Every": settings.tier3Every,
            "fastSlowTiering": settings.fastSlowTiering,
            "smartSensorPolling": settings.smartSensorPolling,
            "recordAllSensors": settings.recordAllSensors,
            "batchMode01": settings.batchMode01,
            "singleFrameHint": settings.singleFrameHint,
            "elmSpeedProfile": settings.elmSpeedProfile.rawValue
        ]
    }

    nonisolated private func mcpInt(_ values: [String: Any], _ key: String) -> Int? {
        guard let raw = values[key] else { return nil }
        if let value = raw as? NSNumber {
            // Exclude actual Booleans while accepting integer + floating NSNumber values.
            if CFGetTypeID(value) == CFBooleanGetTypeID() { return nil }
            let number = value.doubleValue
            guard number.isFinite else { return nil }
            return Int(exactly: number.rounded())
        }
        if let value = raw as? String { return Int(value.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return nil
    }

    nonisolated private func mcpDouble(_ values: [String: Any], _ key: String) -> Double? {
        guard let raw = values[key] else { return nil }
        if let value = raw as? NSNumber {
            if CFGetTypeID(value) == CFBooleanGetTypeID() { return nil }
            return value.doubleValue
        }
        if let value = raw as? String { return Double(value.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return nil
    }

    nonisolated private func mcpBool(_ values: [String: Any], _ key: String) -> Bool? {
        guard let raw = values[key] else { return nil }
        if let value = raw as? Bool { return value }
        if let value = raw as? String {
            switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "true", "1", "yes", "on": return true
            case "false", "0", "no", "off": return false
            default: return nil
            }
        }
        return nil
    }

    nonisolated private func mcpClampedInt(_ value: Int, lower: Int, upper: Int) -> Int {
        min(upper, max(lower, value))
    }

    func mcpGetTuning() async -> [String: Any] {
        let scheduler = settings.schedulerTuning.sanitized()
        let diagnostics = await mcpGetDiagnostics()
        let metricKeys = [
            "fast_cycle_p50_ms", "fast_cycle_p95_ms", "fast_poll_cycle_ms",
            "slow_poll_cycle_ms", "priority_poll_ms", "priority_update_interval_ms",
            "snapshot_stale_values", "snapshot_error_values", "snapshot_unavailable_values",
            "snapshot_generation", "readout_publish_dropped", "readout_publish_interval_ms"
        ]
        var metrics: [String: Any] = [:]
        for key in metricKeys { metrics[key] = diagnostics[key] ?? NSNull() }

        let baseBatchTimeout = await session?.adaptiveBatchTimeoutSeconds ?? 0.8
        let effectiveBatchTimeout = baseBatchTimeout * scheduler.fastBatchTimeoutScale
        let autoSlowTickMs = max(300, settings.pollingIntervalMs * 2)
        let effectiveSlowTickMs = scheduler.slowTickMsOverride > 0 ? scheduler.slowTickMsOverride : autoSlowTickMs

        return [
            "saved": true,
            "persistence_key": "CarOBD.AppSettings.v1",
            "app_polling_active": isDashboardPolling || pollingTask != nil || customPollingTask != nil || slowPollingTask != nil,
            "app_settings": mcpAppSchedulerSettingsDictionary(settings),
            "tuning": mcpSchedulerTuningDictionary(scheduler),
            "metrics": metrics,
            "hero_pids": [
                ["pid": "0x0C", "name": "RPM"],
                ["pid": "0x0D", "name": "speed"],
                ["pid": "0x49", "name": "Throttle"]
            ],
            "hero_pids_fixed": true,
            "max_fast_lane_pids": Self.maxFastLanePIDs,
            "effective_batch_timeout_seconds": effectiveBatchTimeout,
            "effective_slow_tick_ms": effectiveSlowTickMs,
            "effective_slow_request_timeout_seconds": scheduler.slowRequestTimeoutSeconds,
            "effective_custom_request_timeout_seconds": scheduler.customRequestTimeoutSeconds,
            "bounds": [
                "pollingIntervalMs": [50, 1500],
                "heroSecondaryEveryCycles": [1, 12],
                "fastBatchTimeoutScale": [0.5, 1.5],
                "fastFallbackRequestTimeoutSeconds": [0.15, 1.5],
                "slowTickMsOverride": [0, 300, 5000],
                "slowRequestTimeoutSeconds": [0.3, 2.0],
                "slowFallbackTimeoutSeconds": [0.1, 1.0],
                "slowSecondaryLimit": [1, 6],
                "customRequestTimeoutSeconds": [0.3, 2.0],
                "demandedCustomTickInterval": [1, 30],
                "coolantIntervalTicks": [1, 30],
                "tier2Every": [1, 120],
                "tier3Every": [1, 240]
            ],
            "not_tunable_in_this_version": [
                "hero PID identity", "maxFastLanePIDs", "mode01 chunkSize",
                "session .latency/.bulk ordering", "read-only safety"
            ]
        ]
    }

    func mcpSetTuning(values: [String: Any]) async -> [String: Any] {
        let schedulerKeys = Set([
            "heroSecondaryEveryCycles", "fastBatchTimeoutScale", "fastFallbackRequestTimeoutSeconds",
            "slowTickMsOverride", "slowRequestTimeoutSeconds", "slowFallbackTimeoutSeconds",
            "slowSecondaryLimit", "customRequestTimeoutSeconds", "demandedCustomTickInterval", "coolantIntervalTicks"
        ])
        let appKeys = Set([
            "pollingIntervalMs", "tier2Every", "tier3Every", "fastSlowTiering", "smartSensorPolling",
            "recordAllSensors", "batchMode01", "singleFrameHint"
        ])
        let knownKeys = schedulerKeys.union(appKeys)
        var appliedKeys: [String] = []
        var invalidKeys: [String] = []
        var unknownKeys: [String] = []

        for key in values.keys.sorted() {
            if !knownKeys.contains(key) { unknownKeys.append(key) }
        }

        updateSettings { settings in
            func applyInt(_ key: String, lower: Int, upper: Int, set: (inout AppSettings, Int) -> Void) {
                guard values.keys.contains(key) else { return }
                guard let raw = mcpInt(values, key) else { invalidKeys.append(key); return }
                set(&settings, mcpClampedInt(raw, lower: lower, upper: upper))
                appliedKeys.append(key)
            }
            func applySchedulerInt(_ key: String, set: (inout SchedulerTuning, Int) -> Void) {
                guard values.keys.contains(key) else { return }
                guard let raw = mcpInt(values, key) else { invalidKeys.append(key); return }
                var scheduler = settings.schedulerTuning
                set(&scheduler, raw)
                settings.schedulerTuning = scheduler.sanitized()
                appliedKeys.append(key)
            }
            func applySchedulerDouble(_ key: String, set: (inout SchedulerTuning, Double) -> Void) {
                guard values.keys.contains(key) else { return }
                guard let raw = mcpDouble(values, key) else { invalidKeys.append(key); return }
                var scheduler = settings.schedulerTuning
                set(&scheduler, raw)
                settings.schedulerTuning = scheduler.sanitized()
                appliedKeys.append(key)
            }
            func applyBool(_ key: String, set: (inout AppSettings, Bool) -> Void) {
                guard values.keys.contains(key) else { return }
                guard let raw = mcpBool(values, key) else { invalidKeys.append(key); return }
                set(&settings, raw)
                appliedKeys.append(key)
            }

            applyInt("pollingIntervalMs", lower: 50, upper: 1500) { $0.pollingIntervalMs = $1 }
            applyInt("tier2Every", lower: 1, upper: 120) { $0.tier2Every = $1 }
            applyInt("tier3Every", lower: 1, upper: 240) { $0.tier3Every = $1 }
            applyBool("fastSlowTiering") { $0.fastSlowTiering = $1 }
            applyBool("smartSensorPolling") { $0.smartSensorPolling = $1 }
            applyBool("recordAllSensors") { $0.recordAllSensors = $1 }
            applyBool("batchMode01") { $0.batchMode01 = $1 }
            applyBool("singleFrameHint") { $0.singleFrameHint = $1 }

            applySchedulerInt("heroSecondaryEveryCycles") { $0.heroSecondaryEveryCycles = $1 }
            applySchedulerDouble("fastBatchTimeoutScale") { $0.fastBatchTimeoutScale = $1 }
            applySchedulerDouble("fastFallbackRequestTimeoutSeconds") { $0.fastFallbackRequestTimeoutSeconds = $1 }
            applySchedulerInt("slowTickMsOverride") { $0.slowTickMsOverride = $1 }
            applySchedulerDouble("slowRequestTimeoutSeconds") { $0.slowRequestTimeoutSeconds = $1 }
            applySchedulerDouble("slowFallbackTimeoutSeconds") { $0.slowFallbackTimeoutSeconds = $1 }
            applySchedulerInt("slowSecondaryLimit") { $0.slowSecondaryLimit = $1 }
            applySchedulerDouble("customRequestTimeoutSeconds") { $0.customRequestTimeoutSeconds = $1 }
            applySchedulerInt("demandedCustomTickInterval") { $0.demandedCustomTickInterval = $1 }
            applySchedulerInt("coolantIntervalTicks") { $0.coolantIntervalTicks = $1 }
            settings.schedulerTuning = settings.schedulerTuning.sanitized()
        }

        var result = await mcpGetTuning()
        result["applied_keys"] = appliedKeys.sorted()
        result["invalid_keys"] = invalidKeys.sorted()
        result["unknown_keys"] = unknownKeys
        result["ok"] = unknownKeys.isEmpty && invalidKeys.isEmpty
        return result
    }

    func mcpResetTuning() async -> [String: Any] {
        let defaults = AppSettings()
        updateSettings { settings in
            settings.schedulerTuning = .default
            settings.pollingIntervalMs = defaults.pollingIntervalMs
            settings.tier2Every = defaults.tier2Every
            settings.tier3Every = defaults.tier3Every
            settings.fastSlowTiering = defaults.fastSlowTiering
            settings.smartSensorPolling = defaults.smartSensorPolling
            settings.recordAllSensors = defaults.recordAllSensors
            settings.batchMode01 = defaults.batchMode01
            settings.singleFrameHint = defaults.singleFrameHint
        }
        var result = await mcpGetTuning()
        result["reset"] = true
        return result
    }

    func mcpExportTuning() async -> [String: Any] {
        let snapshot = await mcpGetTuning()
        let payload: [String: Any] = [
            "format": "carobd-scheduler-tuning-v1",
            "appSettings": snapshot["app_settings"] ?? [:],
            "schedulerTuning": snapshot["tuning"] ?? [:],
            "metricsAtExport": snapshot["metrics"] ?? [:]
        ]
        let jsonObject = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .prettyPrinted])
        let json = jsonObject.flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return [
            "format": "carobd-scheduler-tuning-v1",
            "saved": true,
            "persistence_key": "CarOBD.AppSettings.v1",
            "recommended_filename": "carobd-scheduler-tuning.json",
            "json": json,
            "payload": payload,
            "restore": [
                "On the same installed app: call carobd_set_tuning with supported appSettings + schedulerTuning fields; restore elmSpeedProfile separately through carobd_control_monitoring set_speed_profile (normal/fast/turbo).",
                "On a clean rebuild/install: restore persisted settings first, or make a source change applying these values as new defaults, then trigger Codemagic and reinstall.",
                "Runtime-saved values persist on the same device across rebuilds; a clean install needs restoring or source-committed defaults."
            ],
            "codemagic": "A source change requires a new Codemagic build + reinstall. Runtime MCP tuning does not require rebuilding."
        ]
    }

    private static func encodeToJSONObject<T: Encodable>(_ value: T) -> Any {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(value),
              let obj = try? JSONSerialization.jsonObject(with: data) else {
            return NSNull()
        }
        return obj
    }

    func mcpExportAll(includeRawTelemetryCSV: Bool) async -> [String: Any] {
        let snap = await mcpSnapshot()
        let diagnostics = await mcpGetDiagnostics()
        let health = await mcpRunHealthCheck()
        let tuning = await mcpGetTuning()
        let logs = await mcpGetLogs(limit: 1500)
        let dtcs = snap.dtcs.map {
            ["code": $0.code, "description": $0.description]
        }

        var recorderInfo: [String: Any] = [
            "is_recording": isRecordingCSV,
            "sample_count": telemetryRecorder.samples.count,
            "route_points_count": telemetryRecorder.routePoints.count,
            "last_csv_file": lastCSVURL?.lastPathComponent ?? "",
            "last_gpx_file": lastGPXURL?.lastPathComponent ?? ""
        ]
        if includeRawTelemetryCSV && !telemetryRecorder.samples.isEmpty {
            recorderInfo["csv"] = telemetryRecorder.exportCSV()
        }

        return [
            "format": "carobd-full-export-v1",
            "exported_at": ISO8601DateFormatter().string(from: Date()),
            "status": [
                "connected": snap.isConnected,
                "status": snap.statusText,
                "adapter": snap.adapterInfo,
                "vin": snap.vin,
                "vehicle_pack": snap.selectedPack,
                "dtc_count": snap.dtcs.count
            ],
            "live_pids": [
                "snapshot_generation": snap.snapshotGeneration,
                "pids": snap.liveValues,
                "text_pids": snap.textValues,
                "freshness": snap.freshness
            ],
            "dtcs": dtcs,
            "diagnostics": diagnostics,
            "health_check": health,
            "tuning": tuning,
            "logs": logs,
            "saved_trips": Self.encodeToJSONObject(savedTrips),
            "fuel_logs": Self.encodeToJSONObject(fuelLogs),
            "maintenance_items": Self.encodeToJSONObject(maintenanceItems),
            "coding_backups": Self.encodeToJSONObject(codingBackups),
            "manual_odometer_km": manualOdometerKm,
            "calculated_fuel_buckets": [
                "elapsed_seconds": calculatedEngine.elapsedSeconds,
                "trip": Self.encodeToJSONObject(calculatedEngine.tripBucket),
                "today": Self.encodeToJSONObject(calculatedEngine.todayBucket),
                "week": Self.encodeToJSONObject(calculatedEngine.weekBucket),
                "total": Self.encodeToJSONObject(calculatedEngine.totalBucket)
            ],
            "calculated_sensors": calculatedSnapshot.valuesByName,
            "telemetry_recorder": recorderInfo
        ]
    }

    func exportAllAppDataFileURL() async -> URL? {
        let payload = await mcpExportAll(includeRawTelemetryCSV: true)
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .prettyPrinted]) else {
            return nil
        }
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let filename = "OBDAgent_Backup_\(fmt.string(from: Date())).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    func importAllAppData(from url: URL) throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "CarOBDImport", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid backup JSON format."])
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var parts: [String] = []

        if let tripsObj = root["saved_trips"], !(tripsObj is NSNull),
           let tripsData = try? JSONSerialization.data(withJSONObject: tripsObj),
           let decodedTrips = try? decoder.decode([TripRecord].self, from: tripsData) {
            TripLogbookStore.save(decodedTrips)
            savedTrips = decodedTrips
            parts.append("\(decodedTrips.count) trips")
        }

        if let fuelObj = root["fuel_logs"], !(fuelObj is NSNull),
           let fuelData = try? JSONSerialization.data(withJSONObject: fuelObj),
           let decodedFuel = try? decoder.decode([FuelFillUpRecord].self, from: fuelData) {
            FuelLogStore.save(decodedFuel)
            fuelLogs = decodedFuel
            parts.append("\(decodedFuel.count) fuel logs")
        }

        if let maintObj = root["maintenance_items"], !(maintObj is NSNull),
           let maintData = try? JSONSerialization.data(withJSONObject: maintObj),
           let decodedMaint = try? decoder.decode([MaintenanceItem].self, from: maintData) {
            MaintenanceStore.save(decodedMaint)
            maintenanceItems = decodedMaint
            parts.append("\(decodedMaint.count) maintenance")
        }

        if let backupsObj = root["coding_backups"], !(backupsObj is NSNull),
           let backupsData = try? JSONSerialization.data(withJSONObject: backupsObj),
           let decodedBackups = try? decoder.decode([CodingBackupRecord].self, from: backupsData) {
            if let encoded = try? JSONEncoder().encode(decodedBackups) {
                try? encoded.write(to: CodingBackupStore.defaultFileURL(), options: .atomic)
            }
            codingBackups = decodedBackups
            parts.append("\(decodedBackups.count) backups")
        }

        if let odo = root["manual_odometer_km"] as? Double {
            updateManualOdometer(odo)
            parts.append("odometer")
        }

        if let tuningObj = root["tuning"] as? [String: Any],
           let innerTuning = tuningObj["tuning"] as? [String: Any] {
            _ = awaitMainSyncApplyTuning(innerTuning)
        }

        if parts.isEmpty {
            throw NSError(domain: "CarOBDImport", code: 2, userInfo: [NSLocalizedDescriptionKey: "No recognizable OBDAgent backup fields found."])
        }
        return "Imported " + parts.joined(separator: ", ") + "."
    }

    private func awaitMainSyncApplyTuning(_ values: [String: Any]) -> Bool {
        var applied = false
        updateSettings { s in
            if let v = values["coolantIntervalTicks"] as? Int { s.schedulerTuning.coolantIntervalTicks = max(1, min(30, v)); applied = true }
            if let v = values["demandedCustomTickInterval"] as? Int { s.schedulerTuning.demandedCustomTickInterval = max(1, min(30, v)); applied = true }
            if let v = values["heroSecondaryEveryCycles"] as? Int { s.schedulerTuning.heroSecondaryEveryCycles = max(1, min(12, v)); applied = true }
            if let v = values["slowSecondaryLimit"] as? Int { s.schedulerTuning.slowSecondaryLimit = max(1, min(6, v)); applied = true }
            if let v = values["slowTickMsOverride"] as? Int { s.schedulerTuning.slowTickMsOverride = max(0, min(5000, v)); applied = true }
            if let v = values["fastBatchTimeoutScale"] as? Double { s.schedulerTuning.fastBatchTimeoutScale = max(0.5, min(1.5, v)); applied = true }
            if let v = values["customRequestTimeoutSeconds"] as? Double { s.schedulerTuning.customRequestTimeoutSeconds = max(0.3, min(2.0, v)); applied = true }
            if let v = values["slowRequestTimeoutSeconds"] as? Double { s.schedulerTuning.slowRequestTimeoutSeconds = max(0.3, min(2.0, v)); applied = true }
        }
        return applied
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
            "fast_poll_cycle_ms": lastPollCycleMs,
            "full_poll_cycle_ms": lastPollCycleMs,
            "fast_cycle_p50_ms": fastCyclePercentiles.p50,
            "fast_cycle_p95_ms": fastCyclePercentiles.p95,
            "slow_poll_cycle_ms": lastSlowCycleMs,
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
            "mode09_cal_ids": mode09Info?.calibrationIDs ?? [],
            "is_relinking": isRelinking,
            "relink_attempts": relinkAttempts,
            "relink_backoff_ms": relinkBackoffMs,
            "relink_reason": relinkReason,
            "last_disconnect_reason": lastDisconnectReason,
            "link_failure_kind": linkFailureKind.rawValue,
            "no_vehicle_data": linkFailureKind == .noVehicleData,
            "connection_stage": connectionStage.stepName,
            "connection_stage_title": connectionStage.title,
            "connection_stage_progress": connectionStage.progress,
            "readout_publish_interval_ms": uiPublishIntervalMs,
            "readout_publish_dropped": uiPublishDropped,
            "readout_snapshot_values": uiLiveValues.count,
            "readout_snapshot_custom_values": uiCustomValues.count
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
            "detail": "polling=\(isDashboardPolling), priority_response_ms=\(lastPriorityPollMs), priority_interval_ms=\(lastPriorityUpdateIntervalMs), fast_cycle_ms=\(lastPollCycleMs), slow_cycle_ms=\(lastSlowCycleMs), profile=\(settings.elmSpeedProfile.rawValue), batchMode01=\(settings.batchMode01)"
        ])
        if isDashboardPolling && (lastPriorityPollMs > 300 || lastPriorityUpdateIntervalMs > 350) && settings.elmSpeedProfile != .turbo {
            recs.append("Fast sensor response was \(lastPriorityPollMs)ms with \(lastPriorityUpdateIntervalMs)ms between updates; check adapter timing and background request load.")
        }
        if isDashboardPolling && lastPollCycleMs > 600 && lastPriorityPollMs <= 300 {
            recs.append("Fast sensors update in \(lastPriorityPollMs)ms but the fast lane cycle is \(lastPollCycleMs)ms; check adapter link quality (slow lane handles tier/custom PIDs separately).")
        }

        let registeredSupportedCount = supportedStandardPIDs.isEmpty
            ? 0
            : PIDRegistry.standardPIDs.filter { supportedStandardPIDs.contains($0.id) }.count
        checks.append([
            "name": "Standard Mode 01 PIDs",
            "status": supportedStandardPIDs.isEmpty ? "warn" : "pass",
            "detail": "\(registeredSupportedCount)/\(PIDRegistry.standardPIDs.count) registered sensor PIDs supported (ECU reports \(supportedStandardPIDs.count) Mode 01 PIDs)"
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

        let perf = PerformanceMonitor.shared
        if perf.thermalState == .serious || perf.thermalState == .critical {
            recs.append("Critical thermal state detected (\(perf.thermalState)). High temperatures may cause hardware throttling or connection instability.")
        }
        if perf.ramMB > 1500 {
            recs.append("High memory usage detected (\(String(format: "%.1f", perf.ramMB)) MB).")
        }

        return [
            "checks": checks,
            "recommendations": recs,
            "ui_layout": uiLayoutInfo,
            "performance": [
                "fps": perf.fps,
                "ram_mb": perf.ramMB,
                "thermal_state": "\(perf.thermalState)",
                "root_body_passes_per_sec": perf.rootBodyPassesPerSecond,
                "dashboard_body_passes_per_sec": perf.dashboardBodyPassesPerSecond
            ],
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
                slowPollingTask?.cancel()
                slowPollingTask = nil
                pollingTask?.cancel()
                pollingTask = nil
                customPollingTask?.cancel()
                customPollingTask = nil
                isPollingCustom = false
                isDashboardPolling = false
                return ["ok": false, "is_polling": false, "error": "Adapter is not connected"]
            }
            if !isDashboardPolling { toggleDashboardPolling() }
            return ["ok": isDashboardPolling, "is_polling": isDashboardPolling]
        case "stop_polling":
            dashboardPollingGeneration += 1
            dashboardPollingTask?.cancel()
            dashboardPollingTask = nil
            slowPollingTask?.cancel()
            slowPollingTask = nil
            let legacyPolling = pollingTask != nil || customPollingTask != nil
            pollingTask?.cancel()
            pollingTask = nil
            customPollingTask?.cancel()
            customPollingTask = nil
            isPollingCustom = false
            let wasPolling = isDashboardPolling || legacyPolling
            isDashboardPolling = false
            if wasPolling { logEvent("All polling stopped") }
            return [
                "ok": true,
                "is_polling": isDashboardPolling,
                "is_polling_custom": isPollingCustom,
                "app_polling_active": false
            ]
        case "start_recording":
            if !isRecordingCSV { startCSVRecording() }
            return ["ok": true, "is_recording_csv": isRecordingCSV]
        case "stop_recording":
            if isRecordingCSV { stopCSVRecording() }
            return ["ok": true, "is_recording_csv": isRecordingCSV, "saved_file": lastCSVURL?.lastPathComponent ?? ""]
        case "monitor_probe":
            // ELM327 ATMA passive bus-monitor capture: streams every bus line
            // for N seconds (value arg, default 3, clamped 1–10), then aborts
            // and resyncs. Read-only toward the vehicle; holds the adapter
            // command permit so polling lanes pause briefly.
            guard let session = session else {
                return ["ok": false, "error": "Adapter is not connected"]
            }
            let seconds = min(max(Double(value ?? "") ?? 3.0, 1.0), 10.0)
            let lines = await session.collectMonitorSample(duration: seconds)
            var canHeaders = Set<String>()
            for line in lines {
                for frame in ISOTPAssembler.assembleCANFrames(line) {
                    canHeaders.insert(frame.header)
                }
            }
            return [
                "ok": true,
                "duration_s": seconds,
                "line_count": lines.count,
                "can_headers": canHeaders.sorted(),
                "sample_lines": Array(lines.prefix(60))
            ]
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

    // MARK: - Engine State

    var isEngineRunning: Bool {
        isConnected && (liveValues[0x0C] ?? 0) > 0
    }
}
