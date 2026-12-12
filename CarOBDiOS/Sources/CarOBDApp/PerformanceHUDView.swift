import SwiftUI
import CarOBDCore

/// Dedicated iPhone SE (1st Gen) / Performance HUD page.
/// Displays live frame rate, RSS memory usage, view invalidation rate,
/// and live readout publish stats to verify optimization impact in real time.
struct PerformanceHUDView: View {
    @ObservedObject private var monitor = PerformanceMonitor.shared
    @EnvironmentObject var vm: OBDViewModel

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    // Header card
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Performance & Resource HUD")
                            .font(CSTheme.textFont(size: 16, weight: .bold))
                            .foregroundColor(CSTheme.textPrimary)
                        Text("Target: iPhone SE 1st Gen (A9 / 2 GB / iOS 15.8). Verifying CPU, GPU, and RAM optimizations.")
                            .font(CSTheme.textFont(size: 12, weight: .regular))
                            .foregroundColor(CSTheme.textSecondary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .csCard()

                    // Metrics Grid
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        hudMetricCard(
                            title: "FRAME RATE",
                            value: "\(monitor.fps)",
                            unit: "fps",
                            subtitle: monitor.fps >= 55 ? "Silky 60 fps" : (monitor.fps >= 25 ? "Stable 30 fps" : "Stuttering"),
                            accent: monitor.fps >= 55 ? CSTheme.connectGreen : CSTheme.amber
                        )

                        hudMetricCard(
                            title: "RSS RAM",
                            value: String(format: "%.1f", monitor.ramMB),
                            unit: "MB",
                            subtitle: monitor.ramMB < 80 ? "Low memory footprint" : "Elevated memory",
                            accent: monitor.ramMB < 80 ? CSTheme.connectGreen : CSTheme.disconnectRed
                        )

                        hudMetricCard(
                            title: "ROOT RENDER PASSES",
                            value: String(format: "%.1f", monitor.rootBodyPassesPerSecond),
                            unit: "/sec",
                            subtitle: monitor.rootBodyPassesPerSecond < 1.0 ? "Optimized (0 churn)" : "Active root churn",
                            accent: monitor.rootBodyPassesPerSecond < 1.0 ? CSTheme.connectGreen : CSTheme.warningAmber
                        )

                        hudMetricCard(
                            title: "DASHBOARD PASSES",
                            value: String(format: "%.1f", monitor.dashboardBodyPassesPerSecond),
                            unit: "/sec",
                            subtitle: "Active page updates",
                            accent: CSTheme.cyanAccent
                        )

                        hudMetricCard(
                            title: "UI READOUT RATE",
                            value: String(format: "%.1f", vm.liveStore.publishesPerSecond),
                            unit: "Hz",
                            subtitle: "Throttled ≤10 Hz snapshot",
                            accent: CSTheme.amber
                        )

                        hudMetricCard(
                            title: "POLL CYCLE TIME",
                            value: "\(vm.lastPollCycleMs)",
                            unit: "ms",
                            subtitle: vm.isDashboardPolling ? "Live ELM327 bus" : "Idle",
                            accent: vm.lastPollCycleMs < 300 ? CSTheme.connectGreen : CSTheme.amber
                        )

                        hudMetricCard(
                            title: "THERMAL STATE",
                            value: thermalStateString(monitor.thermalState),
                            unit: "",
                            subtitle: "Device temperature status",
                            accent: thermalStateColor(monitor.thermalState)
                        )

                    }

                    // Device & Profile info card
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Active Optimization Profile")
                            .font(CSTheme.textFont(size: 13, weight: .bold))
                            .foregroundColor(CSTheme.textPrimary)

                        bulletRow(title: "Legacy Device Mode (Shadow Bypass)", active: CSTheme.isLegacyDevice)
                        bulletRow(title: "Decoupled LiveReadoutStore", active: true)
                        bulletRow(title: "Debounced Flash Persistence (30s)", active: true)
                        bulletRow(title: "GPU Canvas Ticks (150 views removed)", active: true)
                        bulletRow(title: "Bounded Telemetry Recorder", active: true)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .csCard()
                }
                .padding(12)
            }
        }
        .navigationTitle("Performance HUD")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func hudMetricCard(title: String, value: String, unit: String, subtitle: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(CSTheme.textFont(size: 10, weight: .bold))
                .foregroundColor(CSTheme.textSecondary)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(CSTheme.headFont(size: 28, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(accent)
                Text(unit)
                    .font(CSTheme.textFont(size: 12, weight: .semibold))
                    .foregroundColor(accent.opacity(0.8))
            }

            Text(subtitle)
                .font(CSTheme.textFont(size: 10.5, weight: .regular))
                .foregroundColor(CSTheme.textSecondary)
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .csCard()
    }

    private func bulletRow(title: String, active: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: active ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundColor(active ? CSTheme.connectGreen : CSTheme.textSecondary)
            Text(title)
                .font(CSTheme.textFont(size: 12, weight: .medium))
                .foregroundColor(CSTheme.textPrimary)
        }
    }

    private func thermalStateString(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        @unknown default: return "Unknown"
        }
    }

    private func thermalStateColor(_ state: ProcessInfo.ThermalState) -> Color {
        switch state {
        case .nominal: return CSTheme.connectGreen
        case .fair: return CSTheme.amber
        case .serious: return CSTheme.warningAmber
        case .critical: return CSTheme.disconnectRed
        @unknown default: return CSTheme.textSecondary
        }
    }
}

