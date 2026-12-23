import SwiftUI
import UniformTypeIdentifiers
import CarOBDCore

// MARK: - Settings Root Page

struct SettingsAndToolsView: View {
    @EnvironmentObject var vm: OBDViewModel
    @Environment(\.carobdThemeStamp) private var themeStamp

    var body: some View {
        let accent = csAccentColor(for: themeStamp)
        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 8) {
                    NavigationLink(destination: ConnectionSettingsPage()) {
                        CSSettingsRow(
                            title: "Adapter OBDII ELM327",
                            subtitle: "\(vm.connectionType.rawValue) • \(vm.settings.elmSpeedProfile.rawValue)",
                            systemImage: "antenna.radiowaves.left.and.right",
                            tint: accent
                        )
                    }

                    NavigationLink(destination: GarageView()) {
                        CSSettingsRow(
                            title: "Connection profile",
                            subtitle: "i20 N Line",
                            systemImage: "car.fill",
                            tint: accent
                        )
                    }

                    NavigationLink(destination: UnitsSettingsPage()) {
                        CSSettingsRow(
                            title: "Units",
                            subtitle: "\(vm.settings.temperatureUnit.rawValue), \(vm.settings.speedUnit.rawValue), \(vm.settings.pressureUnit.rawValue), km/L",
                            systemImage: "ruler",
                            tint: accent
                        )
                    }

                    NavigationLink(destination: InterfaceSettingsPage()) {
                        CSSettingsRow(
                            title: "Interface",
                            subtitle: "Theme, polling rate (\(vm.settings.pollingIntervalMs) ms)",
                            systemImage: "paintpalette.fill",
                            tint: accent
                        )
                    }

                    NavigationLink(destination: FuelAndGPSSettingsPage()) {
                        CSSettingsRow(
                            title: "Fuel consumption & GPS",
                            subtitle: vm.gpsEnabled ? "GPS + Background logging enabled" : "GPS tracking off",
                            systemImage: "fuelpump.fill",
                            tint: accent
                        )
                    }

                    NavigationLink(destination: SafetyGuardSettingsPage()) {
                        CSSettingsRow(
                            title: "ECU Safety Guard",
                            subtitle: vm.settings.safeReadOnlyMode ? "Safe Read-Only Mode (Zero Risk)" : "Writes Armed (Motion & Voltage Guard)",
                            systemImage: "lock.shield.fill",
                            tint: accent
                        )
                    }

                    NavigationLink(destination: MCPBridgeView()) {
                        CSSettingsRow(
                            title: "Agent MCP Bridge",
                            subtitle: vm.mcpEnabled ? vm.mcpEndpointText : "Off",
                            systemImage: "network",
                            tint: accent
                        )
                    }

                    NavigationLink(destination: DataBackupSettingsPage()) {
                        CSSettingsRow(
                            title: "Export & Import All Data",
                            subtitle: "\(vm.savedTrips.count) trips • \(vm.fuelLogs.count) fuel • \(vm.maintenanceItems.count) care",
                            systemImage: "square.and.arrow.up.on.square.fill",
                            tint: accent
                        )
                    }

                    NavigationLink(destination: AboutAppPage()) {
                        CSSettingsRow(
                            title: "Information",
                            subtitle: "CarOBD / OBDAgent • iOS 15.0+",
                            systemImage: "info.circle.fill",
                            tint: accent
                        )
                    }
                }
                .padding(12)
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Sub-Page: Connection & ELM327 Speed Boost

private struct ConnectionSettingsPage: View {
    @EnvironmentObject var vm: OBDViewModel
    @State private var showBLEScanner = false

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("BLUETOOTH LE ADAPTER")
                            .font(CSTheme.textFont(size: 11, weight: .bold))
                            .foregroundColor(CSTheme.textSecondary)

                        Button {
                            showBLEScanner = true
                        } label: {
                            HStack {
                                Text(vm.selectedBLEDeviceName.isEmpty ? "Auto (First Matching ELM327)" : vm.selectedBLEDeviceName)
                                    .font(CSTheme.textFont(size: 14, weight: .medium))
                                    .foregroundColor(CSTheme.textPrimary)
                                Spacer()
                                Text("Select BLE")
                                    .font(CSTheme.textFont(size: 12, weight: .bold))
                                    .foregroundColor(CSTheme.iconBlue)
                            }
                            .padding(10)
                            .background(CSTheme.surfaceElevated)
                            .cornerRadius(8)
                        }

                        Toggle("Connect on Startup to Last OBD", isOn: Binding(
                            get: { vm.settings.autoConnectLastDevice },
                            set: { val in vm.updateSettings { $0.autoConnectLastDevice = val } }
                        ))
                        .foregroundColor(CSTheme.textPrimary)
                    }
                    .padding(12)
                    .csCard()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("ELM327 SPEED OPTIMIZATION")
                            .font(CSTheme.textFont(size: 11, weight: .bold))
                            .foregroundColor(CSTheme.textSecondary)

                        Picker("Adapter Timing", selection: Binding(
                            get: { vm.settings.elmSpeedProfile },
                            set: { val in vm.updateSettings { $0.elmSpeedProfile = val } }
                        )) {
                            ForEach(ELMSpeedProfile.allCases, id: \.self) { p in
                                Text(p.rawValue).tag(p)
                            }
                        }
                        .pickerStyle(.menu)

                        Toggle("Multi-PID CAN Batching (3-in-1)", isOn: Binding(
                            get: { vm.settings.batchMode01 },
                            set: { val in vm.updateSettings { $0.batchMode01 = val } }
                        ))
                        .foregroundColor(CSTheme.textPrimary)

                        Toggle("Single-Frame Hint (01xx1)", isOn: Binding(
                            get: { vm.settings.singleFrameHint },
                            set: { val in vm.updateSettings { $0.singleFrameHint = val } }
                        ))
                        .foregroundColor(CSTheme.textPrimary)

                        Toggle("Fast/Slow Tiered Polling", isOn: Binding(
                            get: { vm.settings.fastSlowTiering },
                            set: { val in vm.updateSettings { $0.fastSlowTiering = val } }
                        ))
                        .foregroundColor(CSTheme.textPrimary)
                    }
                    .padding(12)
                    .csCard()
                }
                .padding(12)
            }
        }
        .navigationTitle("Adapter OBDII ELM327")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            vm.setConnectionType(.ble)
        }
        .sheet(isPresented: $showBLEScanner) {
            BLEDeviceSelectorSheet { device in
                vm.selectBLEDevice(id: device.id, name: device.name)
            }
        }
    }
}

// MARK: - Sub-Page: Units & Calibration

private struct UnitsSettingsPage: View {
    @EnvironmentObject var vm: OBDViewModel

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    unitCard("Temperature", selection: Binding(
                        get: { vm.settings.temperatureUnit },
                        set: { val in vm.updateSettings { $0.temperatureUnit = val } }
                    ))
                    unitCard("Speed & Distance", selection: Binding(
                        get: { vm.settings.speedUnit },
                        set: { val in vm.updateSettings { $0.speedUnit = val } }
                    ))
                    unitCard("Boost / Pressure", selection: Binding(
                        get: { vm.settings.pressureUnit },
                        set: { val in vm.updateSettings { $0.pressureUnit = val } }
                    ))
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Speed Correction Factor")
                                .foregroundColor(CSTheme.textPrimary)
                            Spacer()
                            Text(String(format: "%.2fx", vm.settings.speedCorrectionFactor))
                                .font(CSTheme.textFont(size: 13, weight: .bold))
                                .monospacedDigit()
                                .foregroundColor(CSTheme.cyanAccent)
                        }
                        Slider(
                            value: Binding(
                                get: { vm.settings.speedCorrectionFactor },
                                set: { v in vm.updateSettings { $0.speedCorrectionFactor = v } }
                            ),
                            in: 0.85...1.15,
                            step: 0.01
                        )
                        Text("OBD PID 0x0D is often 3–4 km/h below the cluster. 1.00x is raw ECU speed. If the cluster reads ~4 km/h higher at 100, set 1.04x (displayed = OBD × factor). GPS/odometer are not changed.")
                            .font(CSTheme.textFont(size: 12, weight: .regular))
                            .foregroundColor(CSTheme.textSecondary)
                    }
                    .padding(12)
                    .csCard()

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Fuel Calibration Factor")
                                .foregroundColor(CSTheme.textPrimary)
                            Spacer()
                            Text(String(format: "%.2fx", vm.settings.fuelCalibrationFactor))
                                .font(CSTheme.textFont(size: 13, weight: .bold))
                                .monospacedDigit()
                                .foregroundColor(CSTheme.connectGreen)
                        }
                        Slider(
                            value: Binding(
                                get: { vm.settings.fuelCalibrationFactor },
                                set: { v in vm.updateSettings { $0.fuelCalibrationFactor = min(max(v, 0.75), 1.35) } }
                            ),
                            in: 0.75...1.35,
                            step: 0.01
                        )
                        Text("Scales fuel flow rate (L/h) to match the car's MID. Raise toward 1.35x if km/L reads high vs the cluster, lower toward 0.75x if km/L reads low. 1.00x uses the empirical model.")
                            .font(CSTheme.textFont(size: 12, weight: .regular))
                            .foregroundColor(CSTheme.textSecondary)
                    }
                    .padding(12)
                    .csCard()
                }
                .padding(12)
            }
        }
        .navigationTitle("Units")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func unitCard<T: Hashable & CaseIterable & RawRepresentable>(
        _ title: String,
        selection: Binding<T>
    ) -> some View where T.RawValue == String, T.AllCases: RandomAccessCollection {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(CSTheme.textFont(size: 13, weight: .semibold))
                .foregroundColor(CSTheme.textSecondary)
            Picker(title, selection: selection) {
                ForEach(T.allCases, id: \.self) { opt in
                    Text(opt.rawValue).tag(opt)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(12)
        .csCard()
    }
}

// MARK: - Sub-Page: Dashboard & Interface

private struct InterfaceSettingsPage: View {
    @EnvironmentObject var vm: OBDViewModel
    @Environment(\.carobdThemeStamp) private var themeStamp

    var body: some View {
        let accent = csAccentColor(for: themeStamp)
        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Light Theme", isOn: Binding(
                            get: { vm.useLightTheme },
                            set: { v in vm.setLightTheme(v) }
                        ))
                        .foregroundColor(CSTheme.textPrimary)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Gauge Accent Color")
                                .font(CSTheme.textFont(size: 13, weight: .semibold))
                                .foregroundColor(CSTheme.textSecondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(AccentColorPreset.allCases) { preset in
                                        Button {
                                            vm.setAccentIndex(preset.rawValue)
                                        } label: {
                                            VStack(spacing: 4) {
                                                Circle()
                                                    .fill(preset.color)
                                                    .frame(width: 28, height: 28)
                                                    .overlay(
                                                        Circle()
                                                            .stroke(vm.accentIndex == preset.rawValue ? CSTheme.textPrimary : Color.clear, lineWidth: 2)
                                                    )
                                                Text(preset.name)
                                                    .font(CSTheme.textFont(size: 10, weight: vm.accentIndex == preset.rawValue ? .bold : .regular))
                                                    .foregroundColor(CSTheme.textSecondary)
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Toggle("Demo Mode (Live Simulation)", isOn: Binding(
                            get: { vm.isDemoMode && vm.isConnected },
                            set: { on in
                                if on {
                                    vm.connectMock()
                                } else if vm.isDemoMode {
                                    vm.disconnect()
                                }
                            }
                        ))
                        .foregroundColor(CSTheme.textPrimary)

                        Stepper(
                            "Polling Interval: \(vm.settings.pollingIntervalMs) ms",
                            value: Binding(
                                get: { vm.settings.pollingIntervalMs },
                                set: { v in vm.updateSettings { $0.pollingIntervalMs = v } }
                            ),
                            in: 50...1500,
                            step: 50
                        )
                        .foregroundColor(CSTheme.textPrimary)
                        Text("Sleep after each fast-lane cycle. Default 150 ms. Raise it if the cheap ELM clone drops PIDs; lower it only if cycles already finish under ~300 ms.")
                            .font(CSTheme.textFont(size: 12, weight: .regular))
                            .foregroundColor(CSTheme.textSecondary)

                        Toggle("Smart Sensor Polling (visible sensors only)", isOn: Binding(
                            get: { vm.settings.smartSensorPolling },
                            set: { val in vm.updateSettings { $0.smartSensorPolling = val } }
                        ))
                        .foregroundColor(CSTheme.textPrimary)
                        Text("When on, off-screen dashboard sensors are not polled (they can go stale). Core calc inputs always stay live. Turn off to poll every supported PID.")
                            .font(CSTheme.textFont(size: 12, weight: .regular))
                            .foregroundColor(CSTheme.textSecondary)

                        Toggle("Record All Sensors", isOn: Binding(
                            get: { vm.settings.recordAllSensors },
                            set: { val in vm.updateSettings { $0.recordAllSensors = val } }
                        ))
                        .foregroundColor(CSTheme.textPrimary)
                        Text("When recording + Smart Sensor Polling, read every supported registered PID + custom PID, including optional throttle-position PIDs. `Throttle` remains accelerator pedal. More reads can slow live data.")
                            .font(CSTheme.textFont(size: 12, weight: .regular))
                            .foregroundColor(CSTheme.textSecondary)
                    }
                    .padding(12)
                    .csCard()
                }
                .padding(12)
            }
        }
        .navigationTitle("Interface")
        .navigationBarTitleDisplayMode(.inline)
        .accentColor(accent)
        .tint(accent)
    }
}

// MARK: - Sub-Page: Fuel & GPS

private struct FuelAndGPSSettingsPage: View {
    @EnvironmentObject var vm: OBDViewModel
    @Environment(\.carobdThemeStamp) private var themeStamp
    @State private var odometerText = ""
    @State private var savedOdometerNotice = false
    @State private var fuelPriceText = ""
    @State private var savedFuelPriceNotice = false

    var body: some View {
        let accent = csAccentColor(for: themeStamp)
        let accentFG = csAccentForeground(for: themeStamp)

        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Enable iPhone GPS Tracking", isOn: Binding(
                            get: { vm.gpsEnabled },
                            set: { vm.toggleGPS($0) }
                        ))
                        .foregroundColor(CSTheme.textPrimary)

                        Toggle("Background GPS Location Recording", isOn: Binding(
                            get: { vm.settings.backgroundLoggingEnabled },
                            set: { vm.toggleBackgroundLogging($0) }
                        ))
                        .foregroundColor(CSTheme.textPrimary)
                        .disabled(!vm.gpsEnabled)

                        Text("Stops GPS automatically when the OBD disconnects and no trip is active so your battery isn't drained overnight.")
                            .font(CSTheme.textFont(size: 11.5, weight: .regular))
                            .foregroundColor(CSTheme.textSecondary)

                        Text("Engine displacement is configured to 0.998 L (i20 N Line) for Speed-Density fuel calculation.")
                            .font(CSTheme.textFont(size: 12, weight: .regular))
                            .foregroundColor(CSTheme.textSecondary)
                    }
                    .padding(12)
                    .csCard()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("FUEL PRICE (₹ / L)")
                            .font(CSTheme.textFont(size: 11, weight: .bold))
                            .foregroundColor(CSTheme.textSecondary)

                        HStack(spacing: 10) {
                            TextField("e.g. 103", text: $fuelPriceText)
                                .keyboardType(.decimalPad)
                                .font(CSTheme.headFont(size: 16, weight: .bold))
                                .monospacedDigit()
                                .foregroundColor(CSTheme.textPrimary)
                                .padding(10)
                                .background(CSTheme.surfaceElevated)
                                .cornerRadius(8)

                            Button("Save") {
                                if let val = Double(fuelPriceText.trimmingCharacters(in: .whitespacesAndNewlines)), val >= 0 {
                                    vm.setFuelPrice(val)
                                    savedFuelPriceNotice = true
                                }
                            }
                            .font(CSTheme.textFont(size: 14, weight: .bold))
                            .foregroundColor(accentFG)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 40)
                            .background(accent)
                            .cornerRadius(8)
                        }

                        Text(savedFuelPriceNotice
                             ? String(format: "Saved: ₹%.2f / L — updated past, current, and future trips.", vm.settings.fuelPricePerLiter)
                             : String(format: "Current fuel price: ₹%.2f / L. Updating recalculates past, current, and future trip costs.", vm.settings.fuelPricePerLiter))
                            .font(CSTheme.textFont(size: 12, weight: .regular))
                            .foregroundColor(savedFuelPriceNotice ? CSTheme.connectGreen : CSTheme.textSecondary)
                    }
                    .padding(12)
                    .csCard()
                    .onAppear {
                        if fuelPriceText.isEmpty {
                            fuelPriceText = String(format: vm.settings.fuelPricePerLiter.truncatingRemainder(dividingBy: 1) == 0 ? "%.0f" : "%.2f", vm.settings.fuelPricePerLiter)
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("VEHICLE ODOMETER (KM)")
                            .font(CSTheme.textFont(size: 11, weight: .bold))
                            .foregroundColor(CSTheme.textSecondary)

                        HStack(spacing: 10) {
                            TextField("e.g. 24500", text: $odometerText)
                                .keyboardType(.decimalPad)
                                .font(CSTheme.headFont(size: 16, weight: .bold))
                                .monospacedDigit()
                                .foregroundColor(CSTheme.textPrimary)
                                .padding(10)
                                .background(CSTheme.surfaceElevated)
                                .cornerRadius(8)

                            Button("Save") {
                                if let val = Double(odometerText.trimmingCharacters(in: .whitespacesAndNewlines)), val >= 0 {
                                    vm.updateManualOdometer(val)
                                    savedOdometerNotice = true
                                }
                            }
                            .font(CSTheme.textFont(size: 14, weight: .bold))
                            .foregroundColor(accentFG)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 40)
                            .background(accent)
                            .cornerRadius(8)
                        }

                        Text(savedOdometerNotice
                             ? "Saved: \(Int(vm.manualOdometerKm)) km"
                             : "Current effective odometer: \(Int(vm.effectiveOdometerKm)) km (used by Care & Fuel logs).")
                            .font(CSTheme.textFont(size: 12, weight: .regular))
                            .foregroundColor(savedOdometerNotice ? CSTheme.connectGreen : CSTheme.textSecondary)
                    }
                    .padding(12)
                    .csCard()
                }
                .padding(12)
            }
        }
        .navigationTitle("Fuel consumption & GPS")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if odometerText.isEmpty && vm.effectiveOdometerKm > 0 {
                odometerText = String(format: "%.0f", vm.effectiveOdometerKm)
            }
        }
    }
}

// MARK: - Sub-Page: Safety Guard

private struct SafetyGuardSettingsPage: View {
    @EnvironmentObject var vm: OBDViewModel

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Safe Read-Only Mode (Zero Risk)", isOn: Binding(
                            get: { vm.settings.safeReadOnlyMode },
                            set: { val in vm.updateSettings { $0.safeReadOnlyMode = val } }
                        ))
                        .foregroundColor(CSTheme.textPrimary)

                        Text(vm.settings.safeReadOnlyMode
                             ? "Active: All ECU writes, coding, actuators, and DTC clears are blocked. Read-only monitoring is 100% safe."
                             : "Unlocked (Writes Armed): Motion (>1 km/h), low voltage (<11.8V), and flash/reset/EEPROM blocks remain enforced.")
                            .font(CSTheme.textFont(size: 13, weight: .regular))
                            .foregroundColor(vm.settings.safeReadOnlyMode ? CSTheme.connectGreen : CSTheme.warningAmber)
                    }
                    .padding(12)
                    .csCard()
                }
                .padding(12)
            }
        }
        .navigationTitle("ECU Safety Guard")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Sub-Page: Information

private struct AboutAppPage: View {
    @Environment(\.carobdThemeStamp) private var themeStamp

    var body: some View {
        let _ = themeStamp
        ZStack {
            CSTheme.background.ignoresSafeArea()
            VStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("OBDAgent")
                        .font(CSTheme.textFont(size: 17, weight: .bold))
                        .foregroundColor(CSTheme.textPrimary)
                    Text("Native SwiftUI iOS 15.0+ OBD-II telemetry, diagnostics, and coding client tailored for the i20 N Line.")
                        .font(CSTheme.textFont(size: 13, weight: .regular))
                        .foregroundColor(CSTheme.textSecondary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .csCard()
                Spacer()
            }
            .padding(12)
        }
        .navigationTitle("Information")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Sub-Page: Export & Import All Data

private enum BackupSheet: Identifiable {
    case share(URL)
    case importPicker

    var id: String {
        switch self {
        case .share(let url): return "share-\(url.lastPathComponent)"
        case .importPicker: return "import-picker"
        }
    }
}

private struct CSDocumentPickerView: UIViewControllerRepresentable {
    let types: [UTType]
    let onPick: (URL) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick, onCancel: onCancel) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        let onCancel: () -> Void

        init(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { onPick(url) } else { onCancel() }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}

private struct DataBackupSettingsPage: View {
    @EnvironmentObject var vm: OBDViewModel
    @Environment(\.carobdThemeStamp) private var themeStamp
    @State private var activeSheet: BackupSheet?
    @State private var statusMessage: String?
    @State private var isError = false
    @State private var isExporting = false

    var body: some View {
        let accent = csAccentColor(for: themeStamp)

        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("FULL APP BACKUP (.JSON)")
                            .font(CSTheme.textFont(size: 11, weight: .bold))
                            .foregroundColor(CSTheme.textSecondary)

                        Text("Exports trips (with GPS routes & telemetry), fuel logs, maintenance items, coding backups, odometer, scheduler tuning, and logs into one JSON file.")
                            .font(CSTheme.textFont(size: 12.5, weight: .regular))
                            .foregroundColor(CSTheme.textSecondary)

                        Button {
                            isExporting = true
                            statusMessage = nil
                            Task {
                                let url = await vm.exportAllAppDataFileURL()
                                isExporting = false
                                if let url {
                                    activeSheet = .share(url)
                                    statusMessage = "Prepared \(url.lastPathComponent)"
                                    isError = false
                                } else {
                                    statusMessage = "Failed to encode backup JSON."
                                    isError = true
                                }
                            }
                        } label: {
                            HStack {
                                Image(systemName: "square.and.arrow.up")
                                Text(isExporting ? "Preparing Backup…" : "Export All Data (.json)")
                            }
                            .font(CSTheme.textFont(size: 14, weight: .bold))
                            .foregroundColor(.black)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(accent)
                            .cornerRadius(10)
                        }
                        .disabled(isExporting)

                        Button {
                            activeSheet = .importPicker
                        } label: {
                            HStack {
                                Image(systemName: "square.and.arrow.down")
                                Text("Import Backup (.json)")
                            }
                            .font(CSTheme.textFont(size: 14, weight: .bold))
                            .foregroundColor(CSTheme.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(CSTheme.surfaceElevated)
                            .cornerRadius(10)
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(CSTheme.border, lineWidth: 1))
                        }

                        if let statusMessage {
                            Text(statusMessage)
                                .font(CSTheme.textFont(size: 12.5, weight: .medium))
                                .foregroundColor(isError ? CSTheme.disconnectRed : CSTheme.connectGreen)
                        }
                    }
                    .padding(14)
                    .csCard()
                }
                .padding(12)
            }
        }
        .navigationTitle("Export & Import All Data")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .share(let url):
                CSShareSheet(items: [url])
            case .importPicker:
                CSDocumentPickerView(types: [.json, .plainText, .data]) { url in
                    activeSheet = nil
                    do {
                        statusMessage = try vm.importAllAppData(from: url)
                        isError = false
                    } catch {
                        statusMessage = "Import failed: \(error.localizedDescription)"
                        isError = true
                    }
                } onCancel: {
                    activeSheet = nil
                }
            }
        }
    }
}
