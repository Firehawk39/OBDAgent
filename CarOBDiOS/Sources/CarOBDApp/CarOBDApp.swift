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
    @Published var tripComputer = TripComputer()
    @Published var accelTimer = AccelerationTimer()
    @Published var isRecordingCSV = false
    @Published var recordedSampleCount = 0
    @Published var lastCSVURL: URL?
    @Published var lastGPXURL: URL?
    @Published var gpsEnabled = false
    @Published var isDashboardPolling = false
    @Published var lastPollCycleMs = 0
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

    let gpsManager = GPSRouteManager()
    let calculatedEngine = CalculatedSensorEngine()

    private var session: ELM327Session?
    private var pollingTask: Task<Void, Never>?
    private var customPollingTask: Task<Void, Never>?
    private var dashboardPollingTask: Task<Void, Never>?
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
        Task {
            supportedStandardPIDs = await session.scanSupportedMode01PIDs()
            ecuProbeResults = await session.probeECUs()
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
        connect(using: BLETransport(targetPeripheralUUID: targetID), label: label)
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
        isConnecting = true
        statusText = "Connecting to ELM (\(label))..."
        logEvent("connect(\(label)) started")
        let newSession = ELM327Session(transport: transport)
        self.session = newSession
        Task {
            do {
                adapterInfo = try await newSession.initialize()
                isConnected = true
                statusText = "ELM Connected (\(adapterInfo)) • Scanning ECU..."
                await fetchVIN()
                supportedStandardPIDs = await newSession.scanSupportedMode01PIDs()
                ecuProbeResults = await newSession.probeECUs()
                let onlineECUs = ecuProbeResults.filter { $0.responded }.count
                isConnecting = false
                statusText = "Connected • \(supportedStandardPIDs.count) PIDs • \(onlineECUs) ECUs"
                logEvent("connect(\(label)) success: \(statusText)")
                if !isDashboardPolling {
                    toggleDashboardPolling()
                }
            } catch {
                isConnecting = false
                isConnected = false
                isDemoMode = false
                statusText = "Error: \(error.localizedDescription)"
                logEvent("connect(\(label)) failed: \(error.localizedDescription)")
            }
        }
    }

    func disconnect() {
        pollingTask?.cancel()
        pollingTask = nil
        customPollingTask?.cancel()
        customPollingTask = nil
        dashboardPollingTask?.cancel()
        dashboardPollingTask = nil
        isPollingCustom = false
        isDashboardPolling = false
        isConnecting = false
        isDemoMode = false
        if isRecordingCSV { stopCSVRecording() }
        if activeTrip.isActive { finishAndSaveTrip() }
        Task {
            await session?.disconnect()
            isConnected = false
            adapterInfo = ""
            statusText = "Disconnected"
        }
    }

    func toggleDashboardPolling() {
        if dashboardPollingTask != nil {
            dashboardPollingTask?.cancel()
            dashboardPollingTask = nil
            isDashboardPolling = false
            logEvent("Dashboard polling stopped")
            return
        }
        isDashboardPolling = true
        logEvent("Dashboard polling started")
        if !activeTrip.isActive { startTrip() }
        dashboardPollingTask = Task {
            await session?.applySpeedProfile(settings.elmSpeedProfile)
            var tick = 0

            // ── Tier definitions ─────────────────────────────────────────────
            // Tier 1 (every tick):  RPM, speed, MAP/boost, TPS, engine load,
            //                       O2/lambda (0x49) — the 6 that need 10 Hz.
            let tier1StdIDs: Set<UInt8> = [0x0C, 0x0D, 0x0B, 0x11, 0x04, 0x49]

            // Tier 2 (every tier2Every ticks):  coolant, throttle 2, voltage,
            //                       oil temp (22E001), boost throttle (22E003),
            //                       knock/misfire (22E00A, 22E00D) — ~3 Hz.
            let tier2CustomCmds: Set<String> = ["22E001", "22E003", "22E00A", "22E00D"]

            // Tier 3 (every tier3Every ticks):  odometer (22E009, 22B002),
            //                       GPF differential pressure (22E002),
            //                       injector pulse widths (22E002) — ~1 Hz.
            let tier3CustomCmds: Set<String> = ["22E009", "22B002", "22E002"]
            // ─────────────────────────────────────────────────────────────────

            while !Task.isCancelled, let session = session {
                let cycleStart = Date()
                let t2 = settings.fastSlowTiering ? settings.tier2Every  : 1
                let t3 = settings.fastSlowTiering ? settings.tier3Every  : 1
                let isTier2 = (tick % t2 == 0)
                let isTier3 = (tick % t3 == 0)

                // ── Standard OBD-II PIDs ──────────────────────────────────────
                let allStd = supportedStandardPIDs.isEmpty
                    ? PIDRegistry.standardPIDs
                    : PIDRegistry.standardPIDs.filter { supportedStandardPIDs.contains($0.id) }
                // Tier 1 always; add remaining std PIDs on tier 2+
                let stdToPoll = isTier2 ? allStd : allStd.filter { tier1StdIDs.contains($0.id) }

                let stdVals = await session.queryMode01Batch(
                    stdToPoll,
                    useBatch: settings.batchMode01,
                    singleFrameHint: settings.singleFrameHint
                )
                for (k, v) in stdVals { liveValues[k] = v }

                // ── Custom PIDs ───────────────────────────────────────────────
                let tcmOffline = ecuProbeResults.contains { $0.header == "7E1" && !$0.responded }
                let customToPoll = customPIDs.filter { pid in
                    if tcmOffline && pid.effectiveHeader == "7E1" { return false }
                    let cmd = pid.command.uppercased()
                    if tier3CustomCmds.contains(cmd) { return isTier3 }
                    if tier2CustomCmds.contains(cmd) { return isTier2 }
                    return true  // unknown commands: always poll (safe default)
                }
                let batch = await session.queryCustomPIDs(customToPoll)
                for (k, v) in batch { customValues[k] = v }

                let cycleMs = Int(Date().timeIntervalSince(cycleStart) * 1000)
                lastPollCycleMs = cycleMs
                tick += 1

                if tick == 1 || tick % 25 == 0 || cycleMs > 600 || liveValues[0x0C] == nil {
                    let rpmStr = liveValues[0x0C].map { String(format: "%.0f", $0) } ?? "nil"
                    let level: LogLevel = (liveValues[0x0C] == nil || cycleMs > 800) ? .warn : .debug
                    AppLogger.shared.log(level, .poll,
                        "tick=\(tick) t2=\(isTier2) t3=\(isTier3) cycle=\(cycleMs)ms " +
                        "std=\(stdVals.count)/\(stdToPoll.count) cust=\(batch.count)/\(customToPoll.count) rpm=\(rpmStr)")
                }

                let now = Date()
                let speedKmh = (liveValues[0x0D] ?? 0) * settings.speedCorrectionFactor
                let maf = liveValues[0x10]
                tripComputer.update(speedKmh: speedKmh, mafGramsPerSec: maf, at: now)
                accelTimer.update(speedKmh: speedKmh, at: now)
                let calcSnap = calculatedEngine.update(
                    standardValues: liveValues,
                    speedCorrectionFactor: settings.speedCorrectionFactor,
                    at: now
                )
                calculatedSnapshot = calcSnap

                if activeTrip.isActive {
                    let oilPid = customPIDs.first(where: { $0.name == "[ECM] Engine oil temperature" })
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

                if let rpm = liveValues[0x0C] {
                    appendHistory(&rpmHistory, value: rpm)
                    appendSensorHistory(key: "STD_0C", value: rpm)
                }
                appendHistory(&speedHistory, value: speedKmh)
                appendSensorHistory(key: "STD_0D", value: speedKmh)
                if let ect = liveValues[0x05] {
                    appendHistory(&coolantHistory, value: ect)
                    appendSensorHistory(key: "STD_05", value: ect)
                }
                if let tps = liveValues[0x11] {
                    appendHistory(&throttleHistory, value: tps)
                    appendSensorHistory(key: "STD_11", value: tps)
                }
                if let boostPsi = calcSnap.valuesByName["Calculated boost (psi)"] {
                    appendHistory(&boostHistory, value: boostPsi)
                    appendSensorHistory(key: "CALC_BOOST", value: boostPsi)
                }
                if let oilPid = customPIDs.first(where: { $0.name.localizedCaseInsensitiveContains("Engine oil temperature") }),
                   let oilVal = customValues[oilPid.id] {
                    appendHistory(&oilTempHistory, value: oilVal)
                    appendSensorHistory(key: "CUST_\(oilPid.id)", value: oilVal)
                }
                for (pidId, val) in liveValues {
                    appendSensorHistory(key: "STD_\(String(format: "%02X", pidId))", value: val)
                }
                for (custId, val) in customValues {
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

                // Only sleep the remainder needed to reach the target interval.
                // If the cycle already took longer, go immediately — no dead wait.
                let targetMs = max(0, settings.pollingIntervalMs - cycleMs)
                if targetMs > 0 {
                    try? await Task.sleep(nanoseconds: UInt64(targetMs) * 1_000_000)
                }
            }
            isDashboardPolling = false
        }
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
        if let odoPid = customPIDs.first(where: { $0.name.localizedCaseInsensitiveContains("Odometer") }),
           let val = customValues[odoPid.id], val > 0 {
            return val
        }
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
            let res = await VehicleCatalogLoader.executeActuator(actuator, start: start, session: session)
            serviceLog.append(contentsOf: res.log)
            lastServiceResult = res.summary
            isExecutingService = false
        }
    }

    func togglePolling() {
        if pollingTask != nil {
            pollingTask?.cancel()
            pollingTask = nil
            return
        }
        pollingTask = Task {
            while !Task.isCancelled, let session = session {
                let stdToPoll = supportedStandardPIDs.isEmpty
                    ? PIDRegistry.standardPIDs
                    : PIDRegistry.standardPIDs.filter { supportedStandardPIDs.contains($0.id) }
                for pid in stdToPoll {
                    if Task.isCancelled { break }
                    if let bytes = try? await session.queryHexBytes(pid.command, expectedHeaderByte: 0x41),
                       let val = pid.decode(Array(bytes.dropFirst(2))) {
                        liveValues[pid.id] = val
                    }
                }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
    }

    func toggleCustomPolling(ecuFilter: String = "All") {
        if customPollingTask != nil {
            customPollingTask?.cancel()
            customPollingTask = nil
            isPollingCustom = false
            return
        }
        isPollingCustom = true
        customPollingTask = Task {
            while !Task.isCancelled, let session = session {
                let targetPIDs = customPIDs.filter { ecuFilter == "All" || $0.ecuCategory == ecuFilter }
                let batch = await session.queryCustomPIDs(targetPIDs)
                for (k, v) in batch {
                    customValues[k] = v
                }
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
            await session.clearAllECUDTCs()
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
        return await HyundaiKiaServiceEngine.readState(for: routine, session: session)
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
                session: session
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
                let resp = try await session.sendRaw(cmd)
                terminalLog.append(resp)
            } catch {
                terminalLog.append("ERR: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - MCPToolDelegate

    func mcpSnapshot() async -> MCPSnapshot {
        var pidMap: [String: Double] = [:]
        for pid in PIDRegistry.standardPIDs {
            if let v = liveValues[pid.id] {
                pidMap[pid.name] = v
            }
        }
        for pid in customPIDs {
            if let v = customValues[pid.id] {
                pidMap[pid.shortName ?? pid.name] = v
            }
        }
        for (k, v) in calculatedSnapshot.valuesByName {
            pidMap[k] = v
        }
        return MCPSnapshot(
            isConnected: isConnected,
            statusText: statusText,
            adapterInfo: adapterInfo,
            vin: vin,
            selectedPack: selectedPack,
            liveValues: pidMap,
            dtcs: dtcs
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
        let resp = try await session.sendRaw(command)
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
        return [
            "app_log": appTail,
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

        let cycleStatus = !isDashboardPolling ? "warn" : (lastPollCycleMs <= 250 ? "pass" : "warn")
        checks.append([
            "name": "Polling & Latency",
            "status": cycleStatus,
            "detail": "polling=\(isDashboardPolling), cycle_ms=\(lastPollCycleMs), profile=\(settings.elmSpeedProfile.rawValue), batchMode01=\(settings.batchMode01)"
        ])
        if isDashboardPolling && lastPollCycleMs > 300 && settings.elmSpeedProfile != .turbo {
            recs.append("Poll cycle is \(lastPollCycleMs)ms; try switching elmSpeedProfile to turbo (ATST0C) or enabling fastSlowTiering.")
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
            if !isDashboardPolling { toggleDashboardPolling() }
            return ["ok": true, "is_polling": isDashboardPolling]
        case "stop_polling":
            if isDashboardPolling { toggleDashboardPolling() }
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
}
