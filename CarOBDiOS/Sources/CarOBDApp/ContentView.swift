import SwiftUI
import CarOBDCore

enum AppTab: String, CaseIterable {
    case live = "Live"
    case trip = "Trip"
    case fuel = "Fuel"
    case care = "Care"
    case vehicle = "Vehicle"

    var icon: String {
        switch self {
        case .live: return "gauge"
        case .trip: return "map.fill"
        case .fuel: return "fuelpump.fill"
        case .care: return "wrench.and.screwdriver.fill"
        case .vehicle: return "car.fill"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var vm: OBDViewModel
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var activeTab: AppTab = .live
    @State private var hideLandscapeChrome = false
    @State private var showConnectionSheet = false
    @Namespace private var tabNamespace

    private var isLandscape: Bool { verticalSizeClass == .compact }

    var body: some View {
        GeometryReader { geo in
            let isWide = isLandscape || geo.size.width > geo.size.height

            ZStack {
                CSTheme.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    if !isWide || !hideLandscapeChrome {
                        veloraTopHeader(isWide: isWide)
                    }

                    Group {
                        switch activeTab {
                        case .live:
                            DashboardView(onToggleFullscreen: {
                                if isWide {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        hideLandscapeChrome.toggle()
                                    }
                                }
                            })
                        case .trip:
                            NavigationView {
                                TripsTabView()
                                    .navigationBarHidden(isWide)
                            }
                            .navigationViewStyle(.stack)
                        case .fuel:
                            NavigationView {
                                FuelTabView()
                                    .navigationBarHidden(isWide)
                            }
                            .navigationViewStyle(.stack)
                        case .care:
                            NavigationView {
                                CareTabView()
                                    .navigationBarHidden(isWide)
                            }
                            .navigationViewStyle(.stack)
                        case .vehicle:
                            NavigationView {
                                VehicleTabView(showConnectionSheet: $showConnectionSheet)
                                    .navigationBarHidden(isWide)
                            }
                            .navigationViewStyle(.stack)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if !isWide {
                        portraitBottomBar
                    }
                }
            }
            .accentColor(CSTheme.amber)
            .preferredColorScheme(vm.useLightTheme ? .light : .dark)
            .id(vm.useLightTheme)
            .statusBar(hidden: isWide)
            .onAppear {
                syncLayout(geo: geo, isWide: isWide)
            }
            .onChange(of: geo.size) { _ in
                syncLayout(geo: geo, isWide: isWide)
            }
            .onChange(of: activeTab) { _ in
                syncLayout(geo: geo, isWide: isWide)
            }
        }
        .sheet(isPresented: $showConnectionSheet) {
            AdapterQuickSheet()
        }
        .onAppear {
            if vm.settings.autoConnectLastDevice && !vm.isConnected && !vm.isConnecting {
                vm.connectSelectedAdapter()
            }
        }
    }

    private func syncLayout(geo: GeometryProxy, isWide: Bool) {
        let sizeClassName = verticalSizeClass == .compact ? "compact" : (verticalSizeClass == .regular ? "regular" : "unknown")
        vm.updateUILayout(
            width: geo.size.width,
            height: geo.size.height,
            safeTop: geo.safeAreaInsets.top,
            safeBottom: geo.safeAreaInsets.bottom,
            safeLeading: geo.safeAreaInsets.leading,
            safeTrailing: geo.safeAreaInsets.trailing,
            isWide: isWide,
            verticalSizeClass: sizeClassName,
            activeTab: activeTab.rawValue
        )
    }

    // MARK: - Velora-Style Floating Top Header (Landscape Nav Pill + Status)

    private func veloraTopHeader(isWide: Bool) -> some View {
        HStack(spacing: 10) {
            // Left: Discreet OBD status + wordmark
            Button {
                showConnectionSheet = true
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(vm.isConnected ? CSTheme.connectGreen : (vm.isConnecting ? CSTheme.amber : CSTheme.disconnectRed))
                        .frame(width: 8, height: 8)
                        .scaleEffect((vm.isConnecting || vm.isDashboardPolling) ? 1.25 : 1.0)
                        .animation(
                            (vm.isConnecting || vm.isDashboardPolling)
                                ? .easeInOut(duration: 0.85).repeatForever(autoreverses: true)
                                : .default,
                            value: vm.isConnecting || vm.isDashboardPolling
                        )
                    Text(vm.isDemoMode && vm.isConnected ? "DEMO" : "OBDAgent")
                        .font(.system(size: isWide ? 14 : 16, weight: .bold, design: .rounded))
                        .foregroundColor(CSTheme.textPrimary)
                    if vm.isDashboardPolling && vm.lastPollCycleMs > 0 {
                        Text("\(vm.lastPollCycleMs)ms")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundColor(CSTheme.amber)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(CSTheme.surface)
                .cornerRadius(18)
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(CSTheme.border, lineWidth: 1))
            }

            Spacer(minLength: 4)

            // Center: Floating Glass Pill Tabs in Landscape (Velora style)
            if isWide {
                HStack(spacing: 4) {
                    ForEach(AppTab.allCases, id: \.self) { tab in
                        let selected = activeTab == tab
                        Button {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                                activeTab = tab
                            }
                        } label: {
                            Text(tab.rawValue)
                                .font(.system(size: 13, weight: selected ? .semibold : .medium))
                                .foregroundColor(selected ? CSTheme.textPrimary : CSTheme.textSecondary)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 6)
                                .background(
                                    ZStack {
                                        if selected {
                                            RoundedRectangle(cornerRadius: 16)
                                                .fill(CSTheme.surfaceElevated)
                                                .matchedGeometryEffect(id: "landscapeTabPill", in: tabNamespace)
                                        }
                                    }
                                )
                        }
                        .buttonStyle(ScalePressButtonStyle())
                    }
                }
                .padding(3)
                .background(CSTheme.surface)
                .cornerRadius(20)
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(CSTheme.border, lineWidth: 1))

                Spacer(minLength: 4)
            }

            // Right: Live Play/Pause + Theme
            HStack(spacing: 8) {
                if vm.isConnected {
                    Button {
                        vm.toggleDashboardPolling()
                    } label: {
                        Image(systemName: vm.isDashboardPolling ? "pause.fill" : "play.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(vm.isDashboardPolling ? CSTheme.amber : CSTheme.connectGreen)
                            .frame(width: 32, height: 32)
                            .background(CSTheme.surface)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(CSTheme.border, lineWidth: 1))
                    }
                } else {
                    Button {
                        vm.connectMock()
                    } label: {
                        Text("Demo")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(CSTheme.amber)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(CSTheme.amberSoft)
                            .cornerRadius(16)
                    }
                }

                Button {
                    vm.setLightTheme(!vm.useLightTheme)
                } label: {
                    Image(systemName: vm.useLightTheme ? "moon.fill" : "sun.max.fill")
                        .font(.system(size: 12.5))
                        .foregroundColor(CSTheme.amber)
                        .frame(width: 32, height: 32)
                        .background(CSTheme.surface)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(CSTheme.border, lineWidth: 1))
                }
            }
        }
        .padding(.horizontal, isWide ? 14 : 12)
        .padding(.vertical, isWide ? 4 : 6)
        .background(CSTheme.background)
    }

    // MARK: - Floating Bottom Tab Bar (iPhone Portrait — Image 3 Style)

    private var portraitBottomBar: some View {
        HStack(spacing: 4) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                let selected = activeTab == tab
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                        activeTab = tab
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 17, weight: selected ? .semibold : .regular))
                            .foregroundColor(selected ? CSTheme.amber : CSTheme.textSecondary)
                        Text(tab.rawValue)
                            .font(.system(size: 10, weight: selected ? .semibold : .medium))
                            .foregroundColor(selected ? CSTheme.amber : CSTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        ZStack {
                            if selected {
                                RoundedRectangle(cornerRadius: 18)
                                    .fill(CSTheme.surfaceElevated)
                                    .matchedGeometryEffect(id: "portraitTabPill", in: tabNamespace)
                            }
                        }
                    )
                }
                .buttonStyle(ScalePressButtonStyle())
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(CSTheme.surface.opacity(0.96))
        .cornerRadius(24)
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(CSTheme.border, lineWidth: 1))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }
}

// MARK: - Quick Adapter Sheet (BLE Device Selector / Wi-Fi)

struct AdapterQuickSheet: View {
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
                                        .foregroundColor(CSTheme.amber)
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
                                .csCard(borderColor: vm.connectionType == type ? CSTheme.amber : CSTheme.border)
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
                                        .foregroundColor(CSTheme.amber)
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
                                        .foregroundColor(CSTheme.amber)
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

                    HStack(spacing: 10) {
                        if vm.isConnected {
                            Button {
                                vm.disconnect()
                                dismiss()
                            } label: {
                                Text("Disconnect")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(CSTheme.disconnectRed)
                                    .cornerRadius(12)
                            }
                        } else {
                            Button {
                                vm.saveWiFiEndpoint(host: hostInput, port: portInput)
                                dismiss()
                                vm.connectSelectedAdapter()
                            } label: {
                                Text("Connect Adapter")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(.black)
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(CSTheme.amber)
                                    .cornerRadius(12)
                            }

                            Button {
                                dismiss()
                                vm.connectMock()
                            } label: {
                                Text("Demo")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(CSTheme.amber)
                                    .frame(width: 88, height: 48)
                                    .csCard(cornerRadius: 12, borderColor: CSTheme.amber)
                            }
                        }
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
                                                .foregroundColor(CSTheme.amber)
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
                                                .foregroundColor(dev.rssi > -70 ? CSTheme.connectGreen : CSTheme.amber)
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
                            .foregroundColor(.black)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(CSTheme.amber)
                            .cornerRadius(10)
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
