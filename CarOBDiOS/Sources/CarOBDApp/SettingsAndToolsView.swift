import SwiftUI
import CarOBDCore

// MARK: - Car Scanner Settings Root Page (setv3-style Menu)

struct SettingsAndToolsView: View {
    @EnvironmentObject var vm: OBDViewModel

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 8) {
                    NavigationLink(destination: ConnectionSettingsPage()) {
                        CSSettingsRow(
                            title: "Adapter OBDII ELM327",
                            subtitle: "\(vm.connectionType.rawValue) • \(vm.settings.elmSpeedProfile.rawValue)",
                            systemImage: "antenna.radiowaves.left.and.right",
                            tint: CSTheme.brandBlue
                        )
                    }

                    NavigationLink(destination: GarageView()) {
                        CSSettingsRow(
                            title: "Connection profile",
                            subtitle: "Hyundai i20 N Line 1.0 T-GDI (BC3 / iMT)",
                            systemImage: "car.side.fill",
                            tint: CSTheme.cyanAccent
                        )
                    }

                    NavigationLink(destination: UnitsSettingsPage()) {
                        CSSettingsRow(
                            title: "Units",
                            subtitle: "\(vm.settings.temperatureUnit.rawValue), \(vm.settings.speedUnit.rawValue), \(vm.settings.pressureUnit.rawValue), \(vm.settings.fuelEconomyUnit.rawValue)",
                            systemImage: "ruler",
                            tint: CSTheme.warningAmber
                        )
                    }

                    NavigationLink(destination: InterfaceSettingsPage()) {
                        CSSettingsRow(
                            title: "Dashboard & Interface",
                            subtitle: "HUD mirror, polling rate (\(vm.settings.pollingIntervalMs) ms)",
                            systemImage: "gauge",
                            tint: CSTheme.indigoAccent
                        )
                    }

                    NavigationLink(destination: FuelAndGPSSettingsPage()) {
                        CSSettingsRow(
                            title: "Fuel consumption & GPS",
                            subtitle: vm.gpsEnabled ? "GPS + Background logging enabled" : "GPS tracking off",
                            systemImage: "fuelpump.fill",
                            tint: CSTheme.connectGreen
                        )
                    }

                    NavigationLink(destination: SafetyGuardSettingsPage()) {
                        CSSettingsRow(
                            title: "ECU Safety Guard",
                            subtitle: vm.settings.safeReadOnlyMode ? "Safe Read-Only Mode (Zero Risk)" : "Writes Armed (Motion & Voltage Guard)",
                            systemImage: "lock.shield.fill",
                            tint: vm.settings.safeReadOnlyMode ? CSTheme.connectGreen : CSTheme.warningAmber
                        )
                    }

                    NavigationLink(destination: CodingBackupsSettingsPage()) {
                        CSSettingsRow(
                            title: "Coding Backups & Restore",
                            subtitle: "\(vm.codingBackups.count) saved ECU backups",
                            systemImage: "externaldrive.badge.timemachine",
                            tint: Color(red: 0.56, green: 0.14, blue: 0.67)
                        )
                    }

                    NavigationLink(destination: MCPBridgeView()) {
                        CSSettingsRow(
                            title: "Agent MCP Bridge",
                            subtitle: vm.mcpEnabled ? vm.mcpEndpointText : "Off",
                            systemImage: "network",
                            tint: Color(red: 0.0, green: 0.78, blue: 0.33)
                        )
                    }

                    NavigationLink(destination: AboutAppPage()) {
                        CSSettingsRow(
                            title: "Information",
                            subtitle: "CarOBD / OBDAgent • iOS 15.0+",
                            systemImage: "info.circle.fill",
                            tint: CSTheme.textSecondary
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
    @State private var hostInput = ""
    @State private var portInput = ""
    @State private var showBLEScanner = false

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("ADAPTER TYPE")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(CSTheme.textSecondary)

                        Picker("Connection Type", selection: Binding(
                            get: { vm.connectionType },
                            set: { vm.setConnectionType($0) }
                        )) {
                            ForEach(AdapterConnectionType.allCases, id: \.self) { t in
                                Text(t.rawValue).tag(t)
                            }
                        }
                        .pickerStyle(.segmented)

                        if vm.connectionType == .ble {
                            Button {
                                showBLEScanner = true
                            } label: {
                                HStack {
                                    Text(vm.selectedBLEDeviceName.isEmpty ? "Auto (First Matching ELM327)" : vm.selectedBLEDeviceName)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundColor(CSTheme.textPrimary)
                                    Spacer()
                                    Text("Select BLE")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(CSTheme.iconBlue)
                                }
                                .padding(10)
                                .background(CSTheme.surfaceElevated)
                                .cornerRadius(8)
                            }
                        }

                        if vm.connectionType == .wifi {
                            HStack(spacing: 8) {
                                TextField("192.168.0.10", text: $hostInput)
                                    .padding(10)
                                    .background(Color.black.opacity(0.3))
                                    .cornerRadius(8)
                                    .foregroundColor(.white)
                                TextField("35000", text: $portInput)
                                    .frame(width: 84)
                                    .padding(10)
                                    .background(Color.black.opacity(0.3))
                                    .cornerRadius(8)
                                    .foregroundColor(.white)
                                Button("Save") {
                                    vm.saveWiFiEndpoint(host: hostInput, port: portInput)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(CSTheme.brandBlue)
                                .foregroundColor(.white)
                                .cornerRadius(8)
                            }
                        }
                    }
                    .padding(12)
                    .csCard()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("ELM327 SPEED OPTIMIZATION")
                            .font(.system(size: 11, weight: .bold))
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

                        Toggle("Multi-PID CAN Batching (6-in-1)", isOn: Binding(
                            get: { vm.settings.batchMode01 },
                            set: { val in vm.updateSettings { $0.batchMode01 = val } }
                        ))
                        .foregroundColor(.white)

                        Toggle("Single-Frame Hint (01xx1)", isOn: Binding(
                            get: { vm.settings.singleFrameHint },
                            set: { val in vm.updateSettings { $0.singleFrameHint = val } }
                        ))
                        .foregroundColor(.white)

                        Toggle("Fast/Slow Tiered Polling", isOn: Binding(
                            get: { vm.settings.fastSlowTiering },
                            set: { val in vm.updateSettings { $0.fastSlowTiering = val } }
                        ))
                        .foregroundColor(.white)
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
            hostInput = vm.wifiHost
            portInput = vm.wifiPort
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
                    unitCard("Fuel Economy", selection: Binding(
                        get: { vm.settings.fuelEconomyUnit },
                        set: { val in vm.updateSettings { $0.fuelEconomyUnit = val } }
                    ))

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Speed Correction Factor")
                                .foregroundColor(.white)
                            Spacer()
                            Text(String(format: "%.2fx", vm.settings.speedCorrectionFactor))
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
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
                .font(.system(size: 13, weight: .semibold))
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

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Car Scanner Light Theme", isOn: Binding(
                            get: { vm.useLightTheme },
                            set: { v in vm.setLightTheme(v) }
                        ))
                        .foregroundColor(CSTheme.textPrimary)

                        Toggle("HUD Mirror Mode", isOn: Binding(
                            get: { vm.settings.hudMirrored },
                            set: { v in vm.updateSettings { $0.hudMirrored = v } }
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
                    }
                    .padding(12)
                    .csCard()
                }
                .padding(12)
            }
        }
        .navigationTitle("Dashboard & Interface")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Sub-Page: Fuel & GPS

private struct FuelAndGPSSettingsPage: View {
    @EnvironmentObject var vm: OBDViewModel

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Enable iPhone GPS Tracking", isOn: Binding(
                            get: { vm.gpsEnabled },
                            set: { vm.toggleGPS($0) }
                        ))
                        .foregroundColor(.white)

                        Toggle("Keep Logging in Background", isOn: Binding(
                            get: { vm.settings.backgroundLoggingEnabled },
                            set: { vm.toggleBackgroundLogging($0) }
                        ))
                        .foregroundColor(.white)
                        .disabled(!vm.gpsEnabled)

                        Text("Engine displacement is configured to 0.998 L (Hyundai i20 N Line 1.0 T-GDI) for Speed-Density fuel calculation.")
                            .font(.system(size: 12))
                            .foregroundColor(CSTheme.textSecondary)
                    }
                    .padding(12)
                    .csCard()
                }
                .padding(12)
            }
        }
        .navigationTitle("Fuel consumption & GPS")
        .navigationBarTitleDisplayMode(.inline)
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
                        .foregroundColor(.white)

                        Text(vm.settings.safeReadOnlyMode
                             ? "Active: All ECU writes, coding, actuators, and DTC clears are blocked. Read-only monitoring is 100% safe."
                             : "Unlocked (Writes Armed): Motion (>1 km/h), low voltage (<11.8V), and flash/reset/EEPROM blocks remain enforced.")
                            .font(.system(size: 13))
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

// MARK: - Sub-Page: Coding Backups & Restore

private struct CodingBackupsSettingsPage: View {
    @EnvironmentObject var vm: OBDViewModel
    @State private var pendingRestore: CodingBackupRecord?
    @State private var showRestoreAlert = false

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 10) {
                    if vm.codingBackups.isEmpty {
                        Text("Automatic backups are created before any coding/service write.")
                            .font(.system(size: 13))
                            .foregroundColor(CSTheme.textSecondary)
                            .padding(24)
                            .frame(maxWidth: .infinity)
                            .csCard()
                    } else {
                        ForEach(vm.codingBackups) { rec in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(rec.routineName)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(.white)
                                    Spacer()
                                    Text(rec.ecuHeader)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(CSTheme.cyanAccent)
                                }
                                Text("Orig: \(rec.originalHex) -> New: \(rec.writtenHex)")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(CSTheme.textSecondary)
                                HStack {
                                    Text(rec.timestamp, style: .date)
                                        .font(.system(size: 11))
                                        .foregroundColor(CSTheme.textSecondary)
                                    Spacer()
                                    Button("Restore Original") {
                                        pendingRestore = rec
                                        showRestoreAlert = true
                                    }
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(CSTheme.brandBlue)
                                    .disabled(!vm.isConnected || vm.isExecutingService)
                                }
                            }
                            .padding(12)
                            .csCard(cornerRadius: 8)
                        }
                    }
                }
                .padding(12)
            }
        }
        .navigationTitle("Coding Backups")
        .navigationBarTitleDisplayMode(.inline)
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
    }
}

// MARK: - Sub-Page: Information

private struct AboutAppPage: View {
    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            VStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Car Scanner Clone (OBDAgent)")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(.white)
                    Text("Native SwiftUI iOS 15.0+ OBD-II telemetry, diagnostics, and coding client tailored for the 2022 Hyundai i20 N Line 1.0 T-GDI iMT (BC3).")
                        .font(.system(size: 13))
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
