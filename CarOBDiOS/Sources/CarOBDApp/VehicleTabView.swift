import SwiftUI
import CarOBDCore

struct VehicleTabView: View {
    @EnvironmentObject var vm: OBDViewModel
    @Environment(\.carobdThemeStamp) private var themeStamp
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Binding var showConnectionSheet: Bool

    private var isLandscape: Bool { verticalSizeClass == .compact }

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 10), count: isLandscape ? 4 : 2)
    }

    var body: some View {
        let accent = csAccentColor(for: themeStamp)
        let accentFG = csAccentForeground(for: themeStamp)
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
                                .foregroundColor(accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("i20 N Line")
                                    .font(CSTheme.textFont(size: 16, weight: .bold))
                                    .foregroundColor(CSTheme.textPrimary)
                                Text("1.0 T-GDI • BI3 • iMT • \(Int(vm.effectiveOdometerKm)) km")
                                    .font(CSTheme.textFont(size: 12, weight: .regular))
                                    .foregroundColor(CSTheme.textSecondary)
                            }
                            Spacer()
                            Button(vm.isConnected ? "Disconnect" : "Connect") {
                                if vm.isConnected {
                                    vm.disconnect()
                                } else {
                                    showConnectionSheet = true
                                }
                            }
                            .font(CSTheme.textFont(size: 12, weight: .bold))
                            .foregroundColor(vm.isConnected ? .white : accentFG)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 36)
                            .background(vm.isConnected ? CSTheme.disconnectRed : accent)
                            .cornerRadius(8)
                        }

                        HStack(spacing: 12) {
                            Label(vm.isConnected ? "ELM Connected" : "ELM Offline", systemImage: "antenna.radiowaves.left.and.right")
                                .foregroundColor(vm.isConnected ? CSTheme.connectGreen : CSTheme.textSecondary)
                            if let b = battVal {
                                Label(String(format: "%.2f V", b), systemImage: "bolt.fill")
                                    .foregroundColor(accent)
                            }
                            if vm.isDashboardPolling && vm.lastPollCycleMs > 0 {
                                Label("\(vm.lastPollCycleMs) ms", systemImage: "timer")
                                    .monospacedDigit()
                                    .foregroundColor(accent)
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
                        NavigationLink(destination: DataRecordingView()) {
                            CSHomeTile(title: "Live Data", systemImage: "chart.xyaxis.line", tint: accent, compact: isLandscape)
                        }
                        NavigationLink(destination: AllSensorsView()) {
                            CSHomeTile(title: "All Sensors", systemImage: "list.bullet.rectangle.portrait", tint: accent, badge: "\(PIDRegistry.standardPIDs.count + vm.customPIDs.count)", compact: isLandscape)
                        }
                        NavigationLink(destination: DTCView()) {
                            CSHomeTile(title: "Trouble Codes", systemImage: "exclamationmark.triangle", tint: vm.dtcs.isEmpty ? accent : CSTheme.disconnectRed, badge: vm.dtcs.isEmpty ? nil : "\(vm.dtcs.count)", compact: isLandscape)
                        }
                        NavigationLink(destination: SpeedTestView()) {
                            CSHomeTile(title: "0–100 Timer", systemImage: "stopwatch", tint: accent, compact: isLandscape)
                        }
                        NavigationLink(destination: ECUInfoView()) {
                            CSHomeTile(title: "ECU Info", systemImage: "cpu", tint: accent, compact: isLandscape)
                        }
                        NavigationLink(destination: TerminalView()) {
                            CSHomeTile(title: "Terminal", systemImage: "terminal", tint: accent, compact: isLandscape)
                        }
                        NavigationLink(destination: MCPBridgeView()) {
                            CSHomeTile(title: "MCP Bridge", systemImage: "network", tint: vm.mcpEnabled ? CSTheme.connectGreen : accent, badge: vm.mcpEnabled ? "ON" : nil, compact: isLandscape)
                        }
                        NavigationLink(destination: SettingsAndToolsView()) {
                            CSHomeTile(title: "Settings", systemImage: "gearshape.fill", tint: accent, compact: isLandscape)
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
