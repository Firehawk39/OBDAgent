import SwiftUI
import CarOBDCore

struct ContentView: View {
    @EnvironmentObject var vm: OBDViewModel
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var showConnectionSetup = false

    private var isLandscape: Bool { verticalSizeClass == .compact }

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: isLandscape ? 8 : 10), count: isLandscape ? 4 : 2)
    }

    var body: some View {
        NavigationView {
            ZStack(alignment: .bottom) {
                CSTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: isLandscape ? 8 : 12) {
                        connectionStatusPanel
                        menuTileGrid
                    }
                    .padding(.horizontal, isLandscape ? 14 : 12)
                    .padding(.top, isLandscape ? 6 : 10)
                    .padding(.bottom, isLandscape ? 72 : 90)
                }

                bottomConnectBar
            }
            .navigationTitle("Car Scanner")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if vm.isDashboardPolling && vm.lastPollCycleMs > 0 {
                        Text("\(vm.lastPollCycleMs) ms")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(vm.lastPollCycleMs < 200 ? .green : CSTheme.warningAmber)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(CSTheme.surfaceElevated)
                            .cornerRadius(6)
                    } else if vm.isDemoMode && vm.isConnected {
                        Text("DEMO")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(CSTheme.warningAmber)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(CSTheme.warningAmber.opacity(0.18))
                            .cornerRadius(6)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 14) {
                        NavigationLink(destination: GarageView()) {
                            Image(systemName: "car.fill")
                                .foregroundColor(.white)
                        }
                        NavigationLink(destination: SettingsAndToolsView()) {
                            Image(systemName: "gearshape.fill")
                                .foregroundColor(.white)
                        }
                    }
                }
            }
            .sheet(isPresented: $showConnectionSetup) {
                AdapterQuickSheet()
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - Top Car Scanner ELM / ECU Status Panel

    private var connectionStatusPanel: some View {
        let battVal = vm.liveValues[0x42] ?? vm.customPIDs.first(where: { $0.name == "[ECM] Battery voltage" }).flatMap { vm.customValues[$0.id] }
        let onlineECUs = vm.ecuProbeResults.filter { $0.responded }.count

        return VStack(spacing: 0) {
            if isLandscape {
                HStack(spacing: 16) {
                    statusLine(
                        label: "ELM",
                        value: vm.isConnected ? (vm.adapterInfo.isEmpty ? "Connected" : vm.adapterInfo) : (vm.isConnecting ? "Connecting..." : "Disconnected"),
                        dotColor: vm.isConnected ? CSTheme.connectGreen : (vm.isConnecting ? CSTheme.warningAmber : CSTheme.disconnectRed)
                    )
                    statusLine(
                        label: "ECU",
                        value: vm.isConnected ? "\(onlineECUs) ECUs • \(vm.supportedStandardPIDs.count) PIDs" : "Disconnected",
                        dotColor: vm.isConnected ? CSTheme.connectGreen : CSTheme.disconnectRed
                    )
                    Spacer()
                    Text("i20 N Line (BC3 / iMT)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(CSTheme.textSecondary)
                    Text(battVal != nil ? String(format: "%.2f V", battVal!) : "--.- V")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(battVal != nil ? .green : CSTheme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.35))
                        .cornerRadius(4)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    LinearGradient(
                        colors: [CSTheme.darkNavy, Color(red: 0.06, green: 0.13, blue: 0.25)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            } else {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        statusLine(
                            label: "ELM connection",
                            value: vm.isConnected ? "Connected (\(vm.adapterInfo.isEmpty ? vm.connectionType.rawValue : vm.adapterInfo))" : (vm.isConnecting ? "Connecting..." : "Disconnected"),
                            dotColor: vm.isConnected ? CSTheme.connectGreen : (vm.isConnecting ? CSTheme.warningAmber : CSTheme.disconnectRed)
                        )
                        statusLine(
                            label: "ECU connection",
                            value: vm.isConnected
                                ? (onlineECUs > 0 ? "Connected • \(onlineECUs) ECUs • \(vm.supportedStandardPIDs.count) PIDs" : "Connected (CAN 11-bit 500k)")
                                : "Disconnected",
                            dotColor: vm.isConnected ? CSTheme.connectGreen : CSTheme.disconnectRed
                        )
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: vm.connectionType == .ble ? "wave.3.right" : "wifi")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(vm.isConnected ? CSTheme.connectGreen : CSTheme.textSecondary)
                            Image(systemName: "location.fill")
                                .font(.system(size: 12))
                                .foregroundColor(vm.gpsEnabled ? CSTheme.iconBlue : CSTheme.textSecondary.opacity(0.45))
                        }

                        Text(battVal != nil ? String(format: "%.2f V", battVal!) : "--.- V")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundColor(battVal != nil ? .green : CSTheme.textSecondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.35))
                            .cornerRadius(5)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    LinearGradient(
                        colors: [CSTheme.darkNavy, Color(red: 0.06, green: 0.13, blue: 0.25)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

                Divider().background(CSTheme.brandBlue.opacity(0.4))

                NavigationLink(destination: GarageView()) {
                    HStack(spacing: 8) {
                        Image(systemName: "car.side.fill")
                            .font(.system(size: 12))
                            .foregroundColor(CSTheme.iconBlue)
                        Text("Profile:")
                            .font(.system(size: 12))
                            .foregroundColor(CSTheme.textSecondary)
                        Text("Hyundai i20 N Line 1.0 T-GDI (BC3 / iMT)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(CSTheme.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        if vm.vin != "-" && !vm.vin.isEmpty {
                            Text(vm.vin)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(CSTheme.textSecondary)
                                .lineLimit(1)
                        }
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(CSTheme.textSecondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(CSTheme.surface)
                }
            }
        }
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(CSTheme.brandBlue.opacity(0.55), lineWidth: 1)
        )
    }

    private func statusLine(label: String, value: String, dotColor: Color) -> some View {
        HStack(spacing: 7) {
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)
            Text("\(label):")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(CSTheme.textSecondary)
            Text(value)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.white)
                .lineLimit(1)
        }
    }

    // MARK: - 16-Tile Car Scanner Home Grid (Uniform Car Scanner Blue Icons)

    private var menuTileGrid: some View {
        LazyVGrid(columns: gridColumns, spacing: isLandscape ? 8 : 10) {
            NavigationLink(destination: DashboardView()) {
                CSHomeTile(
                    title: "Dashboard",
                    systemImage: "speedometer",
                    tint: CSTheme.iconBlue,
                    badge: vm.isDashboardPolling ? "LIVE" : nil,
                    compact: isLandscape
                )
            }

            NavigationLink(destination: LiveDataChartView()) {
                CSHomeTile(
                    title: "Live data",
                    systemImage: "chart.xyaxis.line",
                    tint: CSTheme.iconBlue,
                    compact: isLandscape
                )
            }

            NavigationLink(destination: AllSensorsView()) {
                CSHomeTile(
                    title: "All sensors",
                    systemImage: "list.bullet.rectangle.portrait",
                    tint: CSTheme.iconBlue,
                    badge: "\(PIDRegistry.standardPIDs.count + vm.customPIDs.count)",
                    compact: isLandscape
                )
            }

            NavigationLink(destination: DTCView()) {
                CSHomeTile(
                    title: "Diagnostic trouble codes",
                    systemImage: "exclamationmark.triangle",
                    tint: vm.dtcs.isEmpty ? CSTheme.iconBlue : CSTheme.disconnectRed,
                    badge: vm.dtcs.isEmpty ? nil : "\(vm.dtcs.count)",
                    compact: isLandscape
                )
            }

            NavigationLink(destination: FreezeFrameView()) {
                CSHomeTile(
                    title: "Freeze frame",
                    systemImage: "snowflake",
                    tint: CSTheme.iconBlue,
                    compact: isLandscape
                )
            }

            NavigationLink(destination: EmissionTestsView()) {
                CSHomeTile(
                    title: "Emission tests",
                    systemImage: "smoke",
                    tint: CSTheme.iconBlue,
                    compact: isLandscape
                )
            }

            NavigationLink(destination: Mode06View()) {
                CSHomeTile(
                    title: "Mode 06",
                    systemImage: "checklist",
                    tint: CSTheme.iconBlue,
                    compact: isLandscape
                )
            }

            NavigationLink(destination: StatisticsView()) {
                CSHomeTile(
                    title: "Statistics",
                    systemImage: "fuelpump",
                    tint: CSTheme.iconBlue,
                    badge: vm.savedTrips.isEmpty ? nil : "\(vm.savedTrips.count)",
                    compact: isLandscape
                )
            }

            NavigationLink(destination: SpeedTestView()) {
                CSHomeTile(
                    title: "Acceleration tests",
                    systemImage: "stopwatch",
                    tint: CSTheme.iconBlue,
                    compact: isLandscape
                )
            }

            NavigationLink(destination: DataRecordingView()) {
                CSHomeTile(
                    title: "Data recording",
                    systemImage: "waveform.path.ecg",
                    tint: vm.isRecordingCSV ? CSTheme.disconnectRed : CSTheme.iconBlue,
                    badge: vm.isRecordingCSV ? "REC" : nil,
                    compact: isLandscape
                )
            }

            NavigationLink(destination: ServiceView()) {
                CSHomeTile(
                    title: "Coding & Service",
                    systemImage: "wrench.and.screwdriver",
                    tint: CSTheme.iconBlue,
                    compact: isLandscape
                )
            }

            NavigationLink(destination: ECUInfoView()) {
                CSHomeTile(
                    title: "ECU identifiers",
                    systemImage: "cpu",
                    tint: CSTheme.iconBlue,
                    compact: isLandscape
                )
            }

            NavigationLink(destination: GarageView()) {
                CSHomeTile(
                    title: "My Garage",
                    systemImage: "car.fill",
                    tint: CSTheme.iconBlue,
                    compact: isLandscape
                )
            }

            NavigationLink(destination: TerminalView()) {
                CSHomeTile(
                    title: "Terminal",
                    systemImage: "terminal",
                    tint: CSTheme.iconBlue,
                    compact: isLandscape
                )
            }

            NavigationLink(destination: SettingsAndToolsView()) {
                CSHomeTile(
                    title: "Settings",
                    systemImage: "gearshape.fill",
                    tint: CSTheme.iconBlue,
                    compact: isLandscape
                )
            }

            NavigationLink(destination: MCPBridgeView()) {
                CSHomeTile(
                    title: "MCP Bridge",
                    systemImage: "antenna.radiowaves.left.and.right",
                    tint: vm.mcpEnabled ? CSTheme.connectGreen : CSTheme.iconBlue,
                    badge: vm.mcpEnabled ? "ON" : nil,
                    compact: isLandscape
                )
            }
        }
    }

    // MARK: - Sticky Bottom Connect / Disconnect Bar

    private var bottomConnectBar: some View {
        let btnH: CGFloat = isLandscape ? 38 : 46
        return VStack(spacing: 0) {
            Divider().background(CSTheme.border)

            HStack(spacing: 10) {
                if !vm.isConnected && !vm.isConnecting {
                    Button {
                        showConnectionSetup = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: vm.connectionType == .ble ? "wave.3.right" : "wifi")
                                .font(.system(size: 13, weight: .semibold))
                            Text(vm.connectionType == .ble ? "BLE" : "Wi-Fi")
                                .font(.system(size: 11, weight: .bold))
                        }
                        .foregroundColor(CSTheme.textPrimary)
                        .frame(width: 68, height: btnH)
                        .background(CSTheme.surfaceElevated)
                        .cornerRadius(8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(CSTheme.border, lineWidth: 1)
                        )
                    }

                    Button {
                        vm.connectSelectedAdapter()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "power")
                                .font(.system(size: 15, weight: .bold))
                            Text("CONNECT")
                                .font(.system(size: 15, weight: .bold))
                                .tracking(0.6)
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: btnH)
                        .background(CSTheme.brandBlue)
                        .cornerRadius(8)
                    }

                    Button {
                        vm.connectMock()
                    } label: {
                        Text("DEMO")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(CSTheme.iconBlue)
                            .frame(width: 68, height: btnH)
                            .background(CSTheme.brandBlue.opacity(0.14))
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(CSTheme.brandBlue.opacity(0.6), lineWidth: 1)
                            )
                    }
                } else if vm.isConnecting {
                    HStack(spacing: 10) {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        Text(vm.statusText)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, minHeight: btnH)
                    .background(CSTheme.brandBlue)
                    .cornerRadius(8)

                    Button {
                        vm.disconnect()
                    } label: {
                        Text("CANCEL")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 74, height: btnH)
                            .background(CSTheme.disconnectRed)
                            .cornerRadius(8)
                    }
                } else {
                    Button {
                        vm.toggleDashboardPolling()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: vm.isDashboardPolling ? "stop.fill" : "play.fill")
                            Text(vm.isDashboardPolling ? "STOP LIVE" : "START LIVE")
                                .font(.system(size: 14, weight: .bold))
                        }
                        .foregroundColor(.white)
                        .frame(width: 132, height: btnH)
                        .background(vm.isDashboardPolling ? CSTheme.warningAmber.opacity(0.85) : CSTheme.connectGreen)
                        .cornerRadius(8)
                    }

                    Button {
                        vm.disconnect()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "xmark.circle.fill")
                            Text("DISCONNECT")
                                .font(.system(size: 15, weight: .bold))
                                .tracking(0.5)
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: btnH)
                        .background(CSTheme.disconnectRed)
                        .cornerRadius(8)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, isLandscape ? 6 : 10)
            .background(CSTheme.surface.opacity(0.96))
        }
    }
}

// MARK: - Quick Adapter Sheet (BLE Device Selector / Wi-Fi)

private struct AdapterQuickSheet: View {
    @EnvironmentObject var vm: OBDViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var hostInput: String = ""
    @State private var portInput: String = ""
    @State private var showBLEScanner = false

    var body: some View {
        NavigationView {
            ZStack {
                CSTheme.background.ignoresSafeArea()
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("CONNECTION TYPE")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(CSTheme.textSecondary)

                        ForEach(AdapterConnectionType.allCases, id: \.self) { type in
                            Button {
                                vm.setConnectionType(type)
                            } label: {
                                HStack {
                                    Image(systemName: type == .ble ? "wave.3.right" : "wifi")
                                        .foregroundColor(CSTheme.iconBlue)
                                    Text(type.rawValue)
                                        .foregroundColor(CSTheme.textPrimary)
                                        .font(.system(size: 15, weight: .medium))
                                    Spacer()
                                    if vm.connectionType == type {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(CSTheme.connectGreen)
                                    }
                                }
                                .padding(12)
                                .csCard(borderColor: vm.connectionType == type ? CSTheme.brandBlue : CSTheme.border)
                            }
                        }
                    }

                    if vm.connectionType == .ble {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("BLUETOOTH LE ADAPTER")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(CSTheme.textSecondary)

                            Button {
                                showBLEScanner = true
                            } label: {
                                HStack {
                                    Image(systemName: "dot.radiowaves.left.and.right")
                                        .foregroundColor(CSTheme.iconBlue)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(vm.selectedBLEDeviceName.isEmpty ? "Auto (First Matching ELM327)" : vm.selectedBLEDeviceName)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundColor(CSTheme.textPrimary)
                                        Text(vm.selectedBLEDeviceID?.uuidString ?? "Tap to scan nearby BLE devices")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundColor(CSTheme.textSecondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text("Scan")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(CSTheme.iconBlue)
                                }
                                .padding(12)
                                .csCard()
                            }

                            if vm.selectedBLEDeviceID != nil {
                                Button("Clear Selected Device (Use Auto)") {
                                    vm.selectBLEDevice(id: nil, name: "")
                                }
                                .font(.system(size: 12))
                                .foregroundColor(CSTheme.textSecondary)
                            }
                        }
                    }

                    if vm.connectionType == .wifi {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("WI-FI ELM327 ENDPOINT")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(CSTheme.textSecondary)

                            HStack(spacing: 10) {
                                TextField("192.168.0.10", text: $hostInput)
                                    .padding(10)
                                    .background(CSTheme.surface)
                                    .cornerRadius(8)
                                    .foregroundColor(CSTheme.textPrimary)
                                    .keyboardType(.decimalPad)
                                TextField("35000", text: $portInput)
                                    .frame(width: 84)
                                    .padding(10)
                                    .background(CSTheme.surface)
                                    .cornerRadius(8)
                                    .foregroundColor(CSTheme.textPrimary)
                                    .keyboardType(.numberPad)
                            }
                        }
                    }

                    Spacer()

                    Button {
                        vm.saveWiFiEndpoint(host: hostInput, port: portInput)
                        dismiss()
                        vm.connectSelectedAdapter()
                    } label: {
                        Text("Save & Connect")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(CSTheme.brandBlue)
                            .cornerRadius(10)
                    }
                }
                .padding()
            }
            .navigationTitle("Connection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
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
}

struct BLEDeviceSelectorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var scanner = BLEDiscoveryScanner()
    @State private var includeAll = false
    let onSelect: (BLEDiscoveredDevice) -> Void

    var body: some View {
        NavigationView {
            ZStack {
                CSTheme.background.ignoresSafeArea()
                VStack(spacing: 10) {
                    HStack {
                        Text(scanner.bluetoothStateText)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(CSTheme.textSecondary)
                        Spacer()
                        Toggle("Show All BLE", isOn: $includeAll)
                            .labelsHidden()
                        Text("All BLE")
                            .font(.system(size: 12))
                            .foregroundColor(CSTheme.textSecondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .onChange(of: includeAll) { newVal in
                        scanner.startScanning(includeAll: newVal)
                    }

                    ScrollView {
                        LazyVStack(spacing: 8) {
                            if scanner.devices.isEmpty {
                                VStack(spacing: 10) {
                                    if scanner.isScanning {
                                        ProgressView()
                                    }
                                    Text("Scanning for ELM327 Bluetooth LE adapters...\nMake sure your adapter is plugged into the OBD-II port.")
                                        .font(.system(size: 13))
                                        .foregroundColor(CSTheme.textSecondary)
                                        .multilineTextAlignment(.center)
                                }
                                .padding(28)
                                .frame(maxWidth: .infinity)
                                .csCard()
                            } else {
                                ForEach(scanner.devices) { dev in
                                    Button {
                                        scanner.stopScanning()
                                        onSelect(dev)
                                        dismiss()
                                    } label: {
                                        HStack {
                                            Image(systemName: "wave.3.right")
                                                .foregroundColor(CSTheme.iconBlue)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(dev.name)
                                                    .font(.system(size: 15, weight: .semibold))
                                                    .foregroundColor(CSTheme.textPrimary)
                                                Text(dev.id.uuidString)
                                                    .font(.system(size: 10, design: .monospaced))
                                                    .foregroundColor(CSTheme.textSecondary)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                            Text("\(dev.rssi) dBm")
                                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                                .foregroundColor(dev.rssi > -70 ? CSTheme.connectGreen : CSTheme.warningAmber)
                                        }
                                        .padding(12)
                                        .csCard()
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                    }

                    Button {
                        if scanner.isScanning {
                            scanner.stopScanning()
                        } else {
                            scanner.startScanning(includeAll: includeAll)
                        }
                    } label: {
                        Text(scanner.isScanning ? "Stop Scan" : "Rescan")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(CSTheme.brandBlue)
                            .cornerRadius(8)
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                }
            }
            .navigationTitle("Select BLE Adapter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        scanner.stopScanning()
                        dismiss()
                    }
                }
            }
            .onAppear {
                scanner.startScanning(includeAll: includeAll)
            }
            .onDisappear {
                scanner.stopScanning()
            }
        }
    }
}
