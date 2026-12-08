import SwiftUI
import CarOBDCore

// MARK: - Settings Root Page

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
                            subtitle: "Theme, polling rate (\(vm.settings.pollingIntervalMs) ms)",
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
                            .font(CSTheme.textFont(size: 11, weight: .bold))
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

    var body: some View {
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
                            .font(CSTheme.textFont(size: 12, weight: .regular))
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
    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            VStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("OBDAgent")
                        .font(CSTheme.textFont(size: 17, weight: .bold))
                        .foregroundColor(.white)
                    Text("Native SwiftUI iOS 15.0+ OBD-II telemetry, diagnostics, and coding client tailored for the 2022 Hyundai i20 N Line 1.0 T-GDI iMT (BC3).")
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
