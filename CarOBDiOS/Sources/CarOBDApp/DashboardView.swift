import SwiftUI
import CarOBDCore

struct DashboardView: View {
    @EnvironmentObject var vm: OBDViewModel
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    var onToggleFullscreen: (() -> Void)? = nil

    @State private var selectedPage = 0
    @State private var showSubTabs = true
    @State private var canvasWidgets: [DashboardCanvasWidget] = DashboardCanvasStore.loadWidgets()
    @State private var theme: DashboardTheme = DashboardCanvasStore.loadTheme()

    private let pageTitles = ["10.25\" Grid", "Primary (1+4)", "Charts", "Custom"]
    private var isLandscape: Bool { verticalSizeClass == .compact }

    var body: some View {
        ZStack {
            (vm.settings.hudMirrored ? Color.black : CSTheme.background)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                if showSubTabs && !isLandscape {
                    pageSwitcherBar
                }

                TabView(selection: $selectedPage) {
                    GeometryReader { geo in
                        infotainmentGaugeGrid(size: geo.size)
                            .padding(isLandscape ? 8 : 10)
                    }
                    .tag(0)

                    GeometryReader { geo in
                        primaryOnePlusFourPage(size: geo.size)
                            .padding(8)
                    }
                    .tag(1)

                    GeometryReader { geo in
                        chartsAndTripPage(size: geo.size)
                            .padding(8)
                    }
                    .tag(2)

                    ScrollView {
                        FreeformDashboardCanvas(widgets: $canvasWidgets, theme: $theme)
                            .padding(10)
                    }
                    .tag(3)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .scaleEffect(x: 1, y: vm.settings.hudMirrored ? -1 : 1)
                .onTapGesture(count: 2) {
                    onToggleFullscreen?()
                    if !isLandscape {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showSubTabs.toggle()
                        }
                    }
                }
            }
        }
    }

    private var pageSwitcherBar: some View {
        HStack(spacing: 6) {
            ForEach(0..<pageTitles.count, id: \.self) { idx in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        selectedPage = idx
                    }
                } label: {
                    Text(pageTitles[idx])
                        .font(.system(size: 11.5, weight: selectedPage == idx ? .bold : .medium))
                        .foregroundColor(selectedPage == idx ? .black : CSTheme.textSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(selectedPage == idx ? CSTheme.amber : CSTheme.surface)
                        .cornerRadius(8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(selectedPage == idx ? CSTheme.amber : CSTheme.border, lineWidth: 1)
                        )
                }
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    // MARK: - Page 0: 6x2 Landscape / 2x6 Portrait Infotainment Grid

    @ViewBuilder
    private func infotainmentGaugeGrid(size: CGSize) -> some View {
        let speedConv = vm.formattedValue(vm.liveValues[0x0D] ?? 0, unitCode: 1)
        let rpm = vm.liveValues[0x0C] ?? 0
        let load = vm.liveValues[0x04] ?? 0
        let throttle = vm.liveValues[0x11] ?? 0
        let coolantConv = vm.formattedValue(vm.liveValues[0x05] ?? 0, unitCode: 15)
        let voltage = vm.liveValues[0x42] ?? customVal(matching: "Battery voltage") ?? 0
        let fuelLevel = customVal(matching: "Fuel Level") ?? vm.liveValues[0x2F] ?? 0
        let odoConv = vm.formattedValue(vm.effectiveOdometerKm, unitCode: 3)
        let iatConv = vm.formattedValue(vm.liveValues[0x0F] ?? 0, unitCode: 15)
        let boostRawKpa = (vm.liveValues[0x0B] ?? 101.325) - (vm.liveValues[0x33] ?? 101.325)
        let boostConv = vm.formattedValue(boostRawKpa, unitCode: 5)
        let maf = vm.liveValues[0x10] ?? 0
        let fuelRate = vm.calculatedSnapshot.valuesByName["Calculated instant fuel rate (L/h)"] ?? 0
        let econKmL = vm.calculatedSnapshot.valuesByName["Calculated instant economy (km/L)"] ?? 0

        let wide = isLandscape || size.width > size.height
        let hud = vm.settings.hudMirrored

        let tSpeed = WRRadialGaugeTile(title: "Speed", value: speedConv.value, minValue: 0, maxValue: vm.settings.speedUnit == .kmh ? 220 : 140, unit: speedConv.unit, format: "%.0f", iconName: "speedometer", hudMirrored: hud)
        let tRPM = WRRadialGaugeTile(title: "RPM", value: rpm, minValue: 0, maxValue: 7000, unit: "rpm", format: "%.0f", iconName: "flame.fill", hudMirrored: hud)
        let tLoad = WRRadialGaugeTile(title: "Load", value: load, minValue: 0, maxValue: 100, unit: "%", format: "%.0f", iconName: "gauge", hudMirrored: hud)
        let tThrottle = WRRadialGaugeTile(title: "Throttle", value: throttle, minValue: 0, maxValue: 100, unit: "%", format: "%.0f", iconName: "slider.horizontal.3", hudMirrored: hud)
        let tCoolant = WRAreaSparkTile(title: "Coolant", valueText: String(format: "%.0f", coolantConv.value), unit: coolantConv.unit, iconName: "thermometer", history: vm.coolantHistory, hudMirrored: hud)
        let tVoltage = WRRadialGaugeTile(title: "Voltage", value: voltage, minValue: 9, maxValue: 16, unit: "V", format: "%.1f", iconName: "bolt.fill", hudMirrored: hud)

        let tFuelLvl = WRRadialGaugeTile(title: "Fuel Level", value: fuelLevel, minValue: 0, maxValue: 100, unit: "%", format: "%.0f", iconName: "fuelpump", hudMirrored: hud)
        let tOdo = WROdometerTile(valueText: String(format: "%.0f", odoConv.value), unit: odoConv.unit, hudMirrored: hud)
        let tFuelBars = WRGroupedBarTile(title: "Fuel", headerIcon: "fuelpump.fill", items: [
            WRBarMetricItem(icon: "drop.fill", valueText: String(format: "%.1f", fuelRate), unit: "L/h", ratio: fuelRate / 18.0),
            WRBarMetricItem(icon: "leaf.fill", valueText: String(format: "%.1f", econKmL), unit: "km/L", ratio: econKmL / 28.0),
            WRBarMetricItem(icon: "gauge", valueText: String(format: "%.1f", vm.tripComputer.avgLPer100Km), unit: "L/100", ratio: vm.tripComputer.avgLPer100Km / 20.0)
        ], hudMirrored: hud)
        let tAirBars = WRGroupedBarTile(title: "Air", headerIcon: "wind", items: [
            WRBarMetricItem(icon: "gauge", valueText: String(format: "%.1f", boostConv.value), unit: boostConv.unit, ratio: (boostConv.value + 15) / 40.0),
            WRBarMetricItem(icon: "wind", valueText: String(format: "%.1f", maf), unit: "g/s", ratio: maf / 95.0),
            WRBarMetricItem(icon: "thermometer", valueText: String(format: "%.0f", iatConv.value), unit: iatConv.unit, ratio: (iatConv.value + 10) / 80.0)
        ], hudMirrored: hud)
        let tIntake = WRAreaSparkTile(title: "Intake", valueText: String(format: "%.0f", iatConv.value), unit: iatConv.unit, iconName: "thermometer.sun", history: vm.throttleHistory, hudMirrored: hud)
        let tBoost = WRRadialGaugeTile(title: "Manifold", value: boostConv.value, minValue: vm.settings.pressureUnit == .psi ? -15 : -100, maxValue: vm.settings.pressureUnit == .psi ? 26 : 180, unit: boostConv.unit, format: "%.1f", iconName: "gauge", hudMirrored: hud)

        if wide {
            VStack(spacing: 8) {
                HStack(spacing: 8) { tSpeed; tRPM; tLoad; tThrottle; tCoolant; tVoltage }
                HStack(spacing: 8) { tFuelLvl; tOdo; tFuelBars; tAirBars; tIntake; tBoost }
            }
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    tSpeed.frame(height: 155)
                    tRPM.frame(height: 155)
                    tLoad.frame(height: 155)
                    tThrottle.frame(height: 155)
                    tCoolant.frame(height: 155)
                    tVoltage.frame(height: 155)
                    tFuelLvl.frame(height: 155)
                    tOdo.frame(height: 155)
                    tFuelBars.frame(height: 155)
                    tAirBars.frame(height: 155)
                    tIntake.frame(height: 155)
                    tBoost.frame(height: 155)
                }
            }
        }
    }

    // MARK: - Page 1: Primary 1+4

    @ViewBuilder
    private func primaryOnePlusFourPage(size: CGSize) -> some View {
        let rpm = vm.liveValues[0x0C] ?? 0
        let speedConv = vm.formattedValue(vm.liveValues[0x0D] ?? 0, unitCode: 1)
        let coolantConv = vm.formattedValue(vm.liveValues[0x05] ?? 0, unitCode: 15)
        let boostRawKpa = (vm.liveValues[0x0B] ?? 101.325) - (vm.liveValues[0x33] ?? 101.325)
        let boostConv = vm.formattedValue(boostRawKpa, unitCode: 5)
        let batt = vm.liveValues[0x42] ?? customVal(matching: "Battery voltage") ?? 0
        let wide = isLandscape || size.width > size.height
        let hud = vm.settings.hudMirrored

        let rpmGauge = WRRadialGaugeTile(title: "Engine RPM", value: rpm, minValue: 0, maxValue: 7000, unit: "rpm", format: "%.0f", iconName: "flame.fill", hudMirrored: hud)
        let fourSmall = VStack(spacing: 8) {
            HStack(spacing: 8) {
                WRRadialGaugeTile(title: "Speed", value: speedConv.value, minValue: 0, maxValue: 220, unit: speedConv.unit, format: "%.0f", iconName: "speedometer", hudMirrored: hud)
                WRRadialGaugeTile(title: "Boost", value: boostConv.value, minValue: -15, maxValue: 26, unit: boostConv.unit, format: "%.1f", iconName: "gauge", hudMirrored: hud)
            }
            HStack(spacing: 8) {
                WRRadialGaugeTile(title: "Coolant", value: coolantConv.value, minValue: 0, maxValue: 130, unit: coolantConv.unit, format: "%.0f", iconName: "thermometer", hudMirrored: hud)
                WRRadialGaugeTile(title: "Voltage", value: batt, minValue: 9, maxValue: 16, unit: "V", format: "%.2f", iconName: "bolt.fill", hudMirrored: hud)
            }
        }

        if wide {
            HStack(spacing: 8) {
                rpmGauge.frame(width: max(180, (size.width - 24) * 0.42))
                fourSmall
            }
        } else {
            VStack(spacing: 8) {
                rpmGauge.frame(height: max(180, (size.height - 24) * 0.45))
                fourSmall
            }
        }
    }

    // MARK: - Page 2: Live Charts & Trip

    @ViewBuilder
    private func chartsAndTripPage(size: CGSize) -> some View {
        let distConv = vm.formattedValue(vm.tripComputer.distanceKm, unitCode: 3)
        let avgSpdConv = vm.formattedValue(vm.tripComputer.avgSpeedKmh, unitCode: 1)
        let maxSpdConv = vm.formattedValue(vm.tripComputer.maxSpeedKmh, unitCode: 1)
        let fuelConv = vm.formattedValue(vm.tripComputer.avgLPer100Km, unitCode: 22)
        let wide = isLandscape || size.width > size.height

        if wide {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    CSLineChartCard(title: "Engine RPM", values: vm.rpmHistory, color: CSTheme.amber, unit: "rpm")
                    CSLineChartCard(title: "Vehicle Speed", values: vm.speedHistory, color: CSTheme.cyanAccent, unit: vm.settings.speedUnit.rawValue)
                }
                HStack(spacing: 8) {
                    CSLineChartCard(title: "Calculated Boost", values: vm.boostHistory, color: CSTheme.amber, unit: "psi")
                    CSLineChartCard(title: "Coolant & Oil Temp", values: vm.coolantHistory, secondaryValues: vm.oilTempHistory, color: CSTheme.connectGreen, secondaryColor: CSTheme.amber, unit: "°C")
                }
                HStack(spacing: 8) {
                    CSDigitalTile(title: "DISTANCE", value: String(format: "%.2f", distConv.value), unit: distConv.unit, accent: CSTheme.textPrimary, hudMirrored: vm.settings.hudMirrored)
                    CSDigitalTile(title: "AVG SPEED", value: String(format: "%.1f", avgSpdConv.value), unit: avgSpdConv.unit, accent: CSTheme.cyanAccent, hudMirrored: vm.settings.hudMirrored)
                    CSDigitalTile(title: "MAX SPEED", value: String(format: "%.1f", maxSpdConv.value), unit: maxSpdConv.unit, accent: CSTheme.amber, hudMirrored: vm.settings.hudMirrored)
                    CSDigitalTile(title: "AVG FUEL", value: String(format: "%.1f", fuelConv.value), unit: fuelConv.unit, accent: CSTheme.connectGreen, hudMirrored: vm.settings.hudMirrored)
                }
                .frame(height: 54)
            }
        } else {
            ScrollView {
                VStack(spacing: 10) {
                    CSLineChartCard(title: "Engine RPM", values: vm.rpmHistory, color: CSTheme.amber, unit: "rpm")
                    CSLineChartCard(title: "Vehicle Speed", values: vm.speedHistory, color: CSTheme.cyanAccent, unit: vm.settings.speedUnit.rawValue)
                    CSLineChartCard(title: "Calculated Boost", values: vm.boostHistory, color: CSTheme.amber, unit: "psi")
                    CSLineChartCard(title: "Coolant & Oil Temperature", values: vm.coolantHistory, secondaryValues: vm.oilTempHistory, color: CSTheme.connectGreen, secondaryColor: CSTheme.amber, unit: "°C")
                }
            }
        }
    }

    private func customVal(matching substring: String) -> Double? {
        guard let pid = vm.customPIDs.first(where: { $0.name.localizedCaseInsensitiveContains(substring) }) else {
            return nil
        }
        return vm.customValues[pid.id]
    }
}

// MARK: - Line Chart Card

struct CSLineChartCard: View {
    let title: String
    let values: [Double]
    var secondaryValues: [Double] = []
    let color: Color
    var secondaryColor: Color = .orange
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(CSTheme.textPrimary)
                Spacer()
                if let minV = values.min(), let maxV = values.max(), let last = values.last {
                    Text(String(format: "Min %.1f • Max %.1f • %.1f %@", minV, maxV, last, unit))
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundColor(color)
                }
            }

            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(CSTheme.background.opacity(0.65))

                    Path { p in
                        for row in 1...3 {
                            let y = geo.size.height * CGFloat(row) / 4.0
                            p.move(to: CGPoint(x: 0, y: y))
                            p.addLine(to: CGPoint(x: geo.size.width, y: y))
                        }
                    }
                    .stroke(CSTheme.textPrimary.opacity(0.06), lineWidth: 1)

                    if values.count >= 2 {
                        sparkPath(values, size: geo.size)
                            .stroke(color, lineWidth: 2)
                    } else {
                        Text("Start live polling to plot samples...")
                            .font(.system(size: 11))
                            .foregroundColor(CSTheme.textSecondary)
                    }

                    if secondaryValues.count >= 2 {
                        sparkPath(secondaryValues, size: geo.size)
                            .stroke(secondaryColor, lineWidth: 1.75)
                    }
                }
            }
            .frame(minHeight: 68)
        }
        .padding(10)
        .csCard()
    }

    private func sparkPath(_ pts: [Double], size: CGSize) -> Path {
        let minV = pts.min() ?? 0
        let maxV = pts.max() ?? 1
        let span = max(1e-3, maxV - minV)
        var path = Path()
        for (idx, val) in pts.enumerated() {
            let x = size.width * CGFloat(idx) / CGFloat(max(1, pts.count - 1))
            let y = size.height - ((CGFloat(val - minV) / CGFloat(span)) * (size.height - 12) + 6)
            if idx == 0 { path.move(to: CGPoint(x: x, y: y)) }
            else { path.addLine(to: CGPoint(x: x, y: y)) }
        }
        return path
    }
}
