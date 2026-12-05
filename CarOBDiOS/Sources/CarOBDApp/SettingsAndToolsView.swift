import SwiftUI
import CoreLocation
import UniformTypeIdentifiers
import CarOBDCore

struct SettingsAndToolsView: View {
    @EnvironmentObject var vm: OBDViewModel
    @State private var showShareCSV = false
    @State private var showRouteMap = false
    @State private var shareURL: URL?
    @State private var pendingRestore: CodingBackupRecord?
    @State private var showRestoreAlert = false
    @State private var showCSVImporter = false
    @State private var showDashboardImporter = false
    @State private var importStatusText: String?
    @State private var selectedTrip: TripRecord?

    var body: some View {
        Form {
            Section("ECU & OBD Port Safety Guard") {
                Toggle("Safe Read-Only Mode (Zero Risk)", isOn: Binding(
                    get: { vm.settings.safeReadOnlyMode },
                    set: { val in vm.updateSettings { $0.safeReadOnlyMode = val } }
                ))
                Text(vm.settings.safeReadOnlyMode
                     ? "Active: All ECU writes, coding, actuators, and DTC clears are blocked. Read-only monitoring is 100% safe."
                     : "Unlocked (Writes Armed): Motion (>1 km/h), low voltage (<11.8V), and flash/reset/EEPROM blocks remain enforced.")
                    .font(.caption)
                    .foregroundColor(vm.settings.safeReadOnlyMode ? .green : .orange)
            }

            Section("Vehicle Profile (Dedicated)") {
                HStack {
                    Text("Model").foregroundColor(.secondary)
                    Spacer()
                    Text("Hyundai i20 N Line 1.0 T-GDI (BC3/iMT)")
                        .font(.caption.weight(.semibold))
                        .multilineTextAlignment(.trailing)
                }
                HStack {
                    Text("Custom / Standard PIDs").foregroundColor(.secondary)
                    Spacer()
                    Text("\(vm.customPIDs.count) i20 + \(vm.supportedStandardPIDs.isEmpty ? PIDRegistry.standardPIDs.count : vm.supportedStandardPIDs.count) OBD-II")
                        .font(.caption)
                }
                Button("Probe All i20 ECUs & Supported PIDs") {
                    vm.scanSupportedPIDsAndECUs()
                }
                .disabled(!vm.isConnected)
                ForEach(vm.ecuProbeResults) { ecu in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(ecu.header) • \(ecu.ecuName)").font(.caption.weight(.medium))
                            Text(ecu.summary).font(.caption2).foregroundColor(.secondary)
                        }
                        Spacer()
                        Text(ecu.responded ? "ONLINE" : "OFFLINE")
                            .font(.caption2.bold())
                            .foregroundColor(ecu.responded ? .green : .secondary)
                    }
                }
            }

            Section("Units & Calibration") {
                Picker("Temperature", selection: Binding(
                    get: { vm.settings.temperatureUnit },
                    set: { val in vm.updateSettings { $0.temperatureUnit = val } }
                )) {
                    ForEach(TemperatureUnitPref.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }

                Picker("Speed & Distance", selection: Binding(
                    get: { vm.settings.speedUnit },
                    set: { val in vm.updateSettings { $0.speedUnit = val } }
                )) {
                    ForEach(SpeedUnitPref.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }

                Picker("Boost / Pressure", selection: Binding(
                    get: { vm.settings.pressureUnit },
                    set: { val in vm.updateSettings { $0.pressureUnit = val } }
                )) {
                    ForEach(PressureUnitPref.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }

                Picker("Fuel Economy", selection: Binding(
                    get: { vm.settings.fuelEconomyUnit },
                    set: { val in vm.updateSettings { $0.fuelEconomyUnit = val } }
                )) {
                    ForEach(FuelEconomyUnitPref.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }

                VStack(alignment: .leading) {
                    HStack {
                        Text("Speed Correction Factor")
                        Spacer()
                        Text(String(format: "%.2fx", vm.settings.speedCorrectionFactor))
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { vm.settings.speedCorrectionFactor },
                            set: { v in vm.updateSettings { $0.speedCorrectionFactor = v } }
                        ),
                        in: 0.85...1.15,
                        step: 0.01
                    )
                }

                Stepper(
                    "Polling Interval: \(vm.settings.pollingIntervalMs) ms",
                    value: Binding(
                        get: { vm.settings.pollingIntervalMs },
                        set: { v in vm.updateSettings { $0.pollingIntervalMs = v } }
                    ),
                    in: 50...1500,
                    step: 50
                )

                Toggle("HUD Mirror Mode", isOn: Binding(
                    get: { vm.settings.hudMirrored },
                    set: { v in vm.updateSettings { $0.hudMirrored = v } }
                ))
            }

            Section("ELM327 Speed Boost (Chinese Clone)") {
                Picker("Adapter Timing", selection: Binding(
                    get: { vm.settings.elmSpeedProfile },
                    set: { val in vm.updateSettings { $0.elmSpeedProfile = val } }
                )) {
                    ForEach(ELMSpeedProfile.allCases, id: \.self) { p in
                        Text(p.rawValue).tag(p)
                    }
                }
                Toggle("Multi-PID CAN Batching (6-in-1)", isOn: Binding(
                    get: { vm.settings.batchMode01 },
                    set: { val in vm.updateSettings { $0.batchMode01 = val } }
                ))
                Toggle("Single-Frame Hint (01xx1)", isOn: Binding(
                    get: { vm.settings.singleFrameHint },
                    set: { val in vm.updateSettings { $0.singleFrameHint = val } }
                ))
                Toggle("Fast/Slow Tiered Polling", isOn: Binding(
                    get: { vm.settings.fastSlowTiering },
                    set: { val in vm.updateSettings { $0.fastSlowTiering = val } }
                ))
                if vm.lastPollCycleMs > 0 {
                    HStack {
                        Text("Last Poll Cycle").foregroundColor(.secondary)
                        Spacer()
                        Text("\(vm.lastPollCycleMs) ms")
                            .font(.system(.caption, design: .monospaced))
                    }
                }
            }

            Section("0–100 km/h Acceleration Timer") {
                HStack {
                    Text("State").foregroundColor(.secondary)
                    Spacer()
                    Text(vm.accelTimer.state.rawValue).font(.caption.bold())
                }
                if let t60 = vm.accelTimer.time0To60 {
                    HStack {
                        Text("0–60 km/h").foregroundColor(.secondary)
                        Spacer()
                        Text(String(format: "%.2f s", t60)).monospacedDigit()
                    }
                }
                if let t100 = vm.accelTimer.time0To100 {
                    HStack {
                        Text("0–100 km/h").foregroundColor(.secondary)
                        Spacer()
                        Text(String(format: "%.2f s", t100)).monospacedDigit().font(.headline)
                    }
                }
                if let t60to100 = vm.accelTimer.time60To100 {
                    HStack {
                        Text("60–100 km/h").foregroundColor(.secondary)
                        Spacer()
                        Text(String(format: "%.2f s", t60to100)).monospacedDigit()
                    }
                }
                HStack {
                    Button("Arm Timer") { vm.accelTimer.arm() }
                    Spacer()
                    Button("Reset") { vm.accelTimer.reset() }
                }
            }

            Section("Telemetry CSV & GPS/GPX Route") {
                Toggle("Record GPS Coordinates & GPX", isOn: Binding(
                    get: { vm.gpsEnabled },
                    set: { vm.toggleGPS($0) }
                ))
                HStack {
                    Button(vm.isRecordingCSV ? "Stop & Save Log" : "Start Recording Log") {
                        if vm.isRecordingCSV {
                            vm.stopCSVRecording()
                        } else {
                            vm.startCSVRecording()
                        }
                    }
                    Spacer()
                    Text("\(vm.recordedSampleCount) samples")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                if !vm.recordedRouteCoordinates.isEmpty {
                    Button("View Recorded GPS Route (\(vm.recordedRouteCoordinates.count) pts)") {
                        showRouteMap = true
                    }
                }
                if let csvURL = vm.lastCSVURL {
                    Button("Share CSV (\(csvURL.lastPathComponent))") {
                        shareURL = csvURL
                        showShareCSV = true
                    }
                }
                if let gpxURL = vm.lastGPXURL {
                    Button("Share GPX (\(gpxURL.lastPathComponent))") {
                        shareURL = gpxURL
                        showShareCSV = true
                    }
                }
            }

            Section("Connected-Car Trips (Point A -> Point B)") {
                Toggle("Enable iPhone GPS Tracking", isOn: Binding(
                    get: { vm.gpsEnabled },
                    set: { vm.toggleGPS($0) }
                ))
                Toggle("Keep Logging in Background (Google Maps)", isOn: Binding(
                    get: { vm.settings.backgroundLoggingEnabled },
                    set: { vm.toggleBackgroundLogging($0) }
                ))
                .disabled(!vm.gpsEnabled)
                HStack {
                    Button(vm.activeTrip.isActive ? "End & Save Trip" : "Start New Trip") {
                        if vm.activeTrip.isActive {
                            vm.finishAndSaveTrip()
                        } else {
                            vm.startTrip()
                        }
                    }
                    Spacer()
                    if vm.activeTrip.isActive {
                        Text(String(format: "%.2f km • %d stops", vm.activeTrip.distanceKm, vm.activeTrip.stopsCount))
                            .font(.caption)
                            .foregroundColor(.green)
                    }
                }
                if vm.savedTrips.isEmpty {
                    Text("Trips auto-start when polling begins and save Point A -> B stats, stops, idle time, km/L, and GPS route.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(vm.savedTrips) { trip in
                        Button {
                            selectedTrip = trip
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("\(trip.startPlace) -> \(trip.endPlace)")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(String(format: "%.1f km", trip.distanceKm))
                                        .font(.caption.bold())
                                        .foregroundColor(.accentColor)
                                }
                                Text(String(format: "Max %.0f km/h • Avg %.0f km/h • %.1f km/L • %d stops", trip.maxSpeedKmh, trip.avgSpeedKmh, trip.avgKmPerLiter, trip.stopsCount))
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }

            Section("Telemetry & Layout Import (.csv / dashboard.json)") {
                Button("Import Telemetry .csv Log") {
                    showCSVImporter = true
                }
                Button("Import Dashboard dashboard.json") {
                    showDashboardImporter = true
                }
                if let status = importStatusText {
                    Text(status)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                ForEach(vm.importedLogs) { log in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(log.filename).font(.subheadline.weight(.medium))
                        Text("\(log.samples.count) rows • \(log.columns.count) sensors • \(Int(log.durationSeconds))s")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }

            Section("ECU Coding Backups (\(vm.codingBackups.count))") {
                if vm.codingBackups.isEmpty {
                    Text("Automatic backups are created before any coding/service write.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(vm.codingBackups) { rec in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(rec.routineName).font(.subheadline.weight(.medium))
                                Spacer()
                                Text(rec.ecuHeader).font(.system(.caption2, design: .monospaced))
                            }
                            Text("Orig: \(rec.originalHex)  ->  New: \(rec.writtenHex)")
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundColor(.secondary)
                            HStack {
                                Text(rec.timestamp, style: .date)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                Spacer()
                                Button("Restore Original") {
                                    pendingRestore = rec
                                    showRestoreAlert = true
                                }
                                .font(.caption)
                                .disabled(!vm.isConnected || vm.isExecutingService)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .navigationTitle("Settings & Tools")
        .sheet(isPresented: $showShareCSV) {
            if let url = shareURL {
                ShareSheet(items: [url])
            }
        }
        .sheet(isPresented: $showRouteMap) {
            NavigationView {
                RouteMapView(coordinates: vm.recordedRouteCoordinates)
                    .navigationTitle("Recorded GPS Route")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showRouteMap = false }
                        }
                    }
            }
        }
        .sheet(item: $selectedTrip) { trip in
            NavigationView {
                List {
                    if !trip.routePoints.isEmpty {
                        RouteMapView(
                            coordinates: trip.routePoints.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) },
                            startTitle: "Point A: \(trip.startPlace)",
                            endTitle: "Point B: \(trip.endPlace)"
                        )
                        .frame(height: 240)
                        .listRowInsets(EdgeInsets())
                    }
                    Section("Route & Timing") {
                        HStack { Text("From"); Spacer(); Text(trip.startPlace).foregroundColor(.secondary) }
                        HStack { Text("To"); Spacer(); Text(trip.endPlace).foregroundColor(.secondary) }
                        HStack { Text("Distance"); Spacer(); Text(String(format: "%.2f km", trip.distanceKm)) }
                        HStack { Text("Driving / Idle"); Spacer(); Text("\(Int(trip.drivingSeconds / 60))m / \(Int(trip.idleSeconds / 60))m") }
                        HStack { Text("Starts & Stops"); Spacer(); Text("\(trip.stopsCount) stops") }
                    }
                    Section("Speed & Economy") {
                        HStack { Text("Max Speed"); Spacer(); Text(String(format: "%.1f km/h", trip.maxSpeedKmh)) }
                        HStack { Text("Avg Speed"); Spacer(); Text(String(format: "%.1f km/h", trip.avgSpeedKmh)) }
                        HStack { Text("Avg Economy"); Spacer(); Text(String(format: "%.2f km/L (%.1f L/100km)", trip.avgKmPerLiter, trip.avgLPer100Km)) }
                        HStack { Text("Fuel Used"); Spacer(); Text(String(format: "%.2f L", trip.fuelUsedLiters)) }
                    }
                    Section("Engine & Driving Behavior") {
                        HStack { Text("Max RPM / Boost"); Spacer(); Text(String(format: "%.0f rpm / %.1f psi", trip.maxRPM, trip.maxBoostPsi)) }
                        HStack { Text("Max Coolant / Oil"); Spacer(); Text(String(format: "%.0f°C / %.0f°C", trip.maxCoolantC, trip.maxOilTempC)) }
                        HStack { Text("Elevation Gain"); Spacer(); Text(String(format: "+%.0f m", trip.elevationGainMeters)) }
                        HStack { Text("Rapid Accel / Harsh Brake"); Spacer(); Text("\(trip.rapidAccelCount) / \(trip.harshBrakingCount)") }
                    }
                }
                .navigationTitle("Trip Summary")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { selectedTrip = nil }
                    }
                }
            }
        }
        .alert("Restore ECU Backup?", isPresented: $showRestoreAlert) {
            Button("Restore", role: .destructive) {
                if let rec = pendingRestore {
                    vm.restoreCodingBackup(rec)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let rec = pendingRestore {
                Text("Write original bytes (\(rec.originalHex)) back to ECU \(rec.ecuHeader) for \(rec.routineName)?")
            }
        }
        .fileImporter(
            isPresented: $showCSVImporter,
            allowedContentTypes: [.commaSeparatedText, .plainText],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                if let log = vm.importTelemetryCSV(from: url) {
                    importStatusText = "Imported \(log.filename): \(log.samples.count) rows, \(log.columns.count) sensors."
                } else {
                    importStatusText = "Failed to parse CSV file."
                }
            }
        }
        .fileImporter(
            isPresented: $showDashboardImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                if let res = vm.importDashboardLayout(from: url) {
                    importStatusText = "Imported \(res.widgetsCount) widgets across \(res.pagesCount) pages."
                } else {
                    importStatusText = "Failed to import dashboard.json."
                }
            }
        }
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
