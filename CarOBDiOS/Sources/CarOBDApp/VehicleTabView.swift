import SwiftUI
import CarOBDCore

struct VehicleTabView: View {
    @EnvironmentObject var vm: OBDViewModel
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Binding var showConnectionSheet: Bool

    private var isLandscape: Bool { verticalSizeClass == .compact }

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 10), count: isLandscape ? 4 : 2)
    }

    var body: some View {
        let battVal = vm.uiLiveValues[0x42] ?? vm.customPIDs.first(where: { $0.name == "[ECM] Battery voltage" }).flatMap { vm.uiCustomValues[$0.id] }

        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    // Hero Garage Card
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: "car.fill")
                                .font(CSTheme.textFont(size: 24, weight: .regular))
                                .foregroundColor(CSTheme.amber)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("2022 Hyundai i20 N Line")
                                    .font(CSTheme.textFont(size: 16, weight: .bold))
                                    .foregroundColor(CSTheme.textPrimary)
                                Text("1.0 T-GDI \u{2022} BI3 \u{2022} iMT \u{2022} \(Int(vm.effectiveOdometerKm)) km")
                                    .font(CSTheme.textFont(size: 12, weight: .regular))
                                    .foregroundColor(CSTheme.textSecondary)
                            }
                            Spacer()
                            Button(vm.isConnected ? "Disconnect" : "Connect") {
                                if vm.isConnected {
                                    vm.disconnect()
                                } else {
                                    showConnectionSheet = true
                        NavigationLink(destination: DataRecordingView()) {
                            CSHomeTile(title: "Live Data", systemImage: "chart.xyaxis.line", tint: CSTheme.amber, compact: isLandscape)
                        }
                        NavigationLink(destination: AllSensorsView()) {
                            CSHomeTile(title: "All Sensors", systemImage: "list.bullet.rectangle.portrait", tint: CSTheme.amber, badge: "\(PIDRegistry.standardPIDs.count + vm.customPIDs.count)", compact: isLandscape)
                        }
                        NavigationLink(destination: DTCView()) {
                            CSHomeTile(title: "Trouble Codes", systemImage: "exclamationmark.triangle", tint: vm.dtcs.isEmpty ? CSTheme.amber : CSTheme.disconnectRed, badge: vm.dtcs.isEmpty ? nil : "\(vm.dtcs.count)", compact: isLandscape)
                        }
                        NavigationLink(destination: SpeedTestView()) {
                            CSHomeTile(title: "0\u{2013}100 Timer", systemImage: "stopwatch", tint: CSTheme.amber, compact: isLandscape)
                        }
                        NavigationLink(destination: ECUInfoView()) {
                            CSHomeTile(title: "ECU Info", systemImage: "cpu", tint: CSTheme.amber, compact: isLandscape)
                        }
                        NavigationLink(destination: TerminalView()) {
                            CSHomeTile(title: "Terminal", systemImage: "terminal", tint: CSTheme.amber, compact: isLandscape)
                        }
                        NavigationLink(destination: MCPBridgeView()) {
                            CSHomeTile(title: "MCP Bridge", systemImage: "network", tint: vm.mcpEnabled ? CSTheme.connectGreen : CSTheme.amber, badge: vm.mcpEnabled ? "ON" : nil, compact: isLandscape)
                        }
                        NavigationLink(destination: PerformanceHUDView()) {
                            CSHomeTile(title: "Perf HUD", systemImage: "speedometer", tint: CSTheme.cyanAccent, badge: "SE1", compact: isLandscape)
                        }
                        NavigationLink(destination: SettingsAndToolsView()) {
                            CSHomeTile(title: "Settings", systemImage: "gearshape.fill", tint: CSTheme.amber, compact: isLandscape)
                        }
                    }
                }
                .padding(12)
            }
        }
        .navigationTitle("Vehicle")
        .navigationBarTitleDisplayMode(.inline)
    }
}

                                }
                            }
                            .font(CSTheme.textFont(size: 12, weight: .bold))
                            .foregroundColor(vm.isConnected ? .white : .black)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(vm.isConnected ? CSTheme.disconnectRed : CSTheme.amber)
                            .cornerRadius(8)
                        }

                        HStack(spacing: 12) {
                            Label(vm.isConnected ? "ELM Connected" : "ELM Offline", systemImage: "antenna.radiowaves.left.and.right")
                                .foregroundColor(vm.isConnected ? CSTheme.connectGreen : CSTheme.textSecondary)
                            if let b = battVal {
                                Label(String(format: "%.2f V", b), systemImage: "bolt.fill")
                                    .foregroundColor(CSTheme.amber)
                            }
                            if vm.isDashboardPolling && vm.lastPollCycleMs > 0 {
                                Label("\(vm.lastPollCycleMs) ms", systemImage: "timer")
                                    .monospacedDigit()
                                    .foregroundColor(CSTheme.amber)
                            }
                            if vm.vin != "-" && !vm.vin.isEmpty {
                                Text("VIN: \(vm.vin)")
                                    .foregroundColor(CSTheme.textSecondary)
                            }
                        }
                        .font(CSTheme.textFont(size: 11.5, weight: .medium))
                    }
                    .padding(14)
                    .csCard()

                    LazyVGrid(columns: gridColumns, spacing: 10) {
