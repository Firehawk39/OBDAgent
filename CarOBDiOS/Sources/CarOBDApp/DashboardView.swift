import SwiftUI
import CarOBDCore

struct DashboardView: View {
    @EnvironmentObject var vm: OBDViewModel
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var selectedPage = 0
    @State private var showChrome = true
    @State private var canvasWidgets: [DashboardCanvasWidget] = DashboardCanvasStore.loadWidgets()
    @State private var theme: DashboardTheme = DashboardCanvasStore.loadTheme()

    private let pageTitles = ["Primary (1+4)", "1.0 T-GDI", "Charts", "Digital 4x2", "Custom"]
    private var isLandscape: Bool { verticalSizeClass == .compact }

    var body: some View {
        ZStack {
            (vm.settings.hudMirrored ? Color.black : CSTheme.background)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                if showChrome {
                    dashboardTopBar
                }

                TabView(selection: $selectedPage) {
                    GeometryReader { geo in
                        primaryOnePlusFourPage(size: geo.size)
                            .padding(8)
                    }
                    .tag(0)

                    GeometryReader { geo in
                        turboEnginePage(size: geo.size)
                            .padding(8)
                    }
                    .tag(1)

                    GeometryReader { geo in
                        chartsAndTripPage(size: geo.size)
                            .padding(8)
                    }
                    .tag(2)

                    GeometryReader { geo in
                        digitalTablePage(size: geo.size)
                            .padding(8)
                    }
                    .tag(3)

                    ScrollView {
                        FreeformDashboardCanvas(widgets: $canvasWidgets, theme: $theme)
                            .padding(10)
                    }
                    .tag(4)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .scaleEffect(x: 1, y: vm.settings.hudMirrored ? -1 : 1)
                .onTapGesture(count: 2) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showChrome.toggle()
                    }
                }
            }
        }
        .navigationTitle("Dashboard")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarHidden(!showChrome)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 12) {
                    if vm.isDashboardPolling && vm.lastPollCycleMs > 0 {
                        Text("\(vm.lastPollCycleMs)ms")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(vm.lastPollCycleMs < 200 ? .green : CSTheme.warningAmber)
                    }

                    Button {
                        if vm.isRecordingCSV {
                            vm.stopCSVRecording()
                        } else {
                            vm.startCSVRecording()
                        }
                    } label: {
                        Image(systemName: vm.isRecordingCSV ? "record.circle.fill" : "record.circle")
                            .foregroundColor(vm.isRecordingCSV ? CSTheme.disconnectRed : .white)
                    }
                    .disabled(!vm.isConnected && !vm.isRecordingCSV)

                    Button {
                        vm.updateSettings { $0.hudMirrored.toggle() }
                    } label: {
                        Text("HUD")
                            .font(.system(size: 11, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(vm.settings.hudMirrored ? Color.green.opacity(0.28) : CSTheme.surfaceElevated)
                            .foregroundColor(vm.settings.hudMirrored ? .green : .white)
                            .cornerRadius(5)
                    }

                    Button {
                        vm.toggleDashboardPolling()
                    } label: {
                        Image(systemName: vm.isDashboardPolling ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 18))
                            .foregroundColor(vm.isConnected ? (vm.isDashboardPolling ? CSTheme.warningAmber : CSTheme.connectGreen) : CSTheme.textSecondary)
                    }
                    .disabled(!vm.isConnected)
                }
            }
        }
    }

    // MARK: - Top Page Switcher Bar

    private var dashboardTopBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(0..<pageTitles.count, id: \.self) { idx in
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                selectedPage = idx
                            }
                        } label: {
                            Text(pageTitles[idx])
                                .font(.system(size: 12, weight: selectedPage == idx ? .bold : .medium))
                                .foregroundColor(selectedPage == idx ? .white : CSTheme.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(selectedPage == idx ? CSTheme.brandBlue : CSTheme.surface)
                                .cornerRadius(6)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(selectedPage == idx ? CSTheme.brandBlue : CSTheme.border, lineWidth: 1)
                                )
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
            }
        }
        .background(Color(red: 0.08, green: 0.10, blue: 0.14))
    }

    // MARK: - Page 1: Responsive 1 Big + 4 Small (Portrait Stacked / Landscape Side-by-Side)

    @ViewBuilder
    private func primaryOnePlusFourPage(size: CGSize) -> some View {
        let rpm = vm.liveValues[0x0C] ?? 0
        let speedConv = vm.formattedValue(vm.liveValues[0x0D] ?? 0, unitCode: 1)
        let coolantConv = vm.formattedValue(vm.liveValues[0x05] ?? 0, unitCode: 15)
        let boostRawKpa = (vm.liveValues[0x0B] ?? 101.325) - (vm.liveValues[0x33] ?? 101.325)
        let boostConv = vm.formattedValue(boostRawKpa, unitCode: 5)
        let batt = vm.liveValues[0x42] ?? customVal(matching: "Battery voltage") ?? 0

        let wide = isLandscape || size.width > size.height

        let rpmGauge = CSCircularGauge(
            title: "Engine RPM",
            value: rpm,
            minValue: 0,
            maxValue: 7000,
            redlineStart: 6200,
            unit: "rpm",
            format: "%.0f",
            accent: CSTheme.brandBlue,
            hudMirrored: vm.settings.hudMirrored,
            isLarge: true
        )

        let fourSmall = VStack(spacing: 8) {
            HStack(spacing: 8) {
                CSCircularGauge(
                    title: "Vehicle Speed",
                    value: speedConv.value,
                    minValue: 0,
                    maxValue: vm.settings.speedUnit == .kmh ? 220 : 140,
                    unit: speedConv.unit,
                    format: "%.0f",
                    accent: CSTheme.cyanAccent,
                    hudMirrored: vm.settings.hudMirrored
                )
                CSCircularGauge(
                    title: "Calculated Boost",
                    value: boostConv.value,
                    minValue: vm.settings.pressureUnit == .psi ? -15 : (vm.settings.pressureUnit == .bar ? -1.0 : -100),
                    maxValue: vm.settings.pressureUnit == .psi ? 26 : (vm.settings.pressureUnit == .bar ? 1.8 : 180),
                    unit: boostConv.unit,
                    format: "%.1f",
                    accent: CSTheme.warningAmber,
                    hudMirrored: vm.settings.hudMirrored
                )
            }
            HStack(spacing: 8) {
                CSCircularGauge(
                    title: "Coolant Temp",
                    value: coolantConv.value,
                    minValue: 0,
                    maxValue: vm.settings.temperatureUnit == .celsius ? 130 : 265,
                    redlineStart: vm.settings.temperatureUnit == .celsius ? 108 : 226,
                    unit: coolantConv.unit,
                    format: "%.0f",
                    accent: Color(red: 0.0, green: 0.72, blue: 0.58),
                    hudMirrored: vm.settings.hudMirrored
                )
                CSCircularGauge(
                    title: "Control Module Voltage",
                    value: batt,
                    minValue: 9,
                    maxValue: 16,
                    unit: "V",
                    format: "%.2f",
                    accent: CSTheme.connectGreen,
                    hudMirrored: vm.settings.hudMirrored
                )
            }
        }

        if wide {
            HStack(spacing: 8) {
                rpmGauge
                    .frame(width: max(180, (size.width - 24) * 0.42))
                fourSmall
            }
        } else {
            VStack(spacing: 8) {
                rpmGauge
                    .frame(height: max(180, (size.height - 24) * 0.45))
                fourSmall
            }
        }
    }

    // MARK: - Page 2: Responsive 1.0 T-GDI 6-Gauge (2x3 Portrait / 3x2 Landscape)

    @ViewBuilder
    private func turboEnginePage(size: CGSize) -> some View {
        let boostRawKpa = (vm.liveValues[0x0B] ?? 101.325) - (vm.liveValues[0x33] ?? 101.325)
        let boostConv = vm.formattedValue(boostRawKpa, unitCode: 5)
        let throttle = vm.liveValues[0x11] ?? 0
        let load = vm.liveValues[0x04] ?? 0
        let iatConv = vm.formattedValue(vm.liveValues[0x0F] ?? 0, unitCode: 15)
        let oilTempRaw = customVal(matching: "Engine oil temperature") ?? 0
        let oilConv = vm.formattedValue(oilTempRaw, unitCode: 15)
        let instantKmL = vm.calculatedSnapshot.valuesByName["Calculated instant economy (km/L)"] ?? 0
        let instantL100 = vm.calculatedSnapshot.valuesByName["Calculated instant economy (L/100km)"] ?? 0
        let econVal: Double = vm.settings.fuelEconomyUnit == .kmPerL ? instantKmL : (vm.settings.fuelEconomyUnit == .mpg ? instantKmL * 2.35215 : instantL100)
        let econUnit = vm.settings.fuelEconomyUnit.rawValue

        let wide = isLandscape || size.width > size.height

        let g1 = CSCircularGauge(title: "Boost Pressure", value: boostConv.value, minValue: vm.settings.pressureUnit == .psi ? -15 : -100, maxValue: vm.settings.pressureUnit == .psi ? 26 : 180, unit: boostConv.unit, format: "%.1f", accent: CSTheme.warningAmber, hudMirrored: vm.settings.hudMirrored)
        let g2 = CSCircularGauge(title: "Throttle Position", value: throttle, minValue: 0, maxValue: 100, unit: "%", format: "%.1f", accent: CSTheme.brandBlue, hudMirrored: vm.settings.hudMirrored)
        let g3 = CSCircularGauge(title: "Calculated Load", value: load, minValue: 0, maxValue: 100, unit: "%", format: "%.1f", accent: CSTheme.indigoAccent, hudMirrored: vm.settings.hudMirrored)
        let g4 = CSCircularGauge(title: "Intake Air Temp", value: iatConv.value, minValue: -10, maxValue: vm.settings.temperatureUnit == .celsius ? 90 : 195, unit: iatConv.unit, format: "%.0f", accent: CSTheme.cyanAccent, hudMirrored: vm.settings.hudMirrored)
        let g5 = CSCircularGauge(title: "Engine Oil Temp", value: oilConv.value, minValue: 0, maxValue: vm.settings.temperatureUnit == .celsius ? 140 : 285, redlineStart: vm.settings.temperatureUnit == .celsius ? 120 : 248, unit: oilConv.unit, format: "%.0f", accent: Color(red: 0.67, green: 0.28, blue: 0.74), hudMirrored: vm.settings.hudMirrored)
        let g6 = CSCircularGauge(title: "Instant Economy", value: econVal, minValue: 0, maxValue: vm.settings.fuelEconomyUnit == .kmPerL ? 30 : (vm.settings.fuelEconomyUnit == .mpg ? 60 : 25), unit: econUnit, format: "%.1f", accent: CSTheme.connectGreen, hudMirrored: vm.settings.hudMirrored)

        if wide {
            VStack(spacing: 8) {
                HStack(spacing: 8) { g1; g2; g3 }
                HStack(spacing: 8) { g4; g5; g6 }
            }
        } else {
            VStack(spacing: 8) {
                HStack(spacing: 8) { g1; g2 }
                HStack(spacing: 8) { g3; g4 }
                HStack(spacing: 8) { g5; g6 }
            }
        }
    }

    // MARK: - Page 3: Live Charts & Trip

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
                    CSLineChartCard(title: "Engine RPM", values: vm.rpmHistory, color: CSTheme.brandBlue, unit: "rpm")
                    CSLineChartCard(title: "Vehicle Speed", values: vm.speedHistory, color: CSTheme.cyanAccent, unit: vm.settings.speedUnit.rawValue)
                }
                HStack(spacing: 8) {
                    CSLineChartCard(title: "Calculated Boost", values: vm.boostHistory, color: CSTheme.warningAmber, unit: "psi")
                    CSLineChartCard(title: "Coolant & Oil Temp", values: vm.coolantHistory, secondaryValues: vm.oilTempHistory, color: CSTheme.connectGreen, secondaryColor: Color(red: 0.96, green: 0.32, blue: 0.12), unit: "°C")
                }
                HStack(spacing: 8) {
                    CSDigitalTile(title: "DISTANCE", value: String(format: "%.2f", distConv.value), unit: distConv.unit, accent: .white, hudMirrored: vm.settings.hudMirrored)
                    CSDigitalTile(title: "AVG SPEED", value: String(format: "%.1f", avgSpdConv.value), unit: avgSpdConv.unit, accent: CSTheme.cyanAccent, hudMirrored: vm.settings.hudMirrored)
                    CSDigitalTile(title: "MAX SPEED", value: String(format: "%.1f", maxSpdConv.value), unit: maxSpdConv.unit, accent: CSTheme.warningAmber, hudMirrored: vm.settings.hudMirrored)
                    CSDigitalTile(title: "AVG FUEL", value: String(format: "%.1f", fuelConv.value), unit: fuelConv.unit, accent: CSTheme.connectGreen, hudMirrored: vm.settings.hudMirrored)
                }
                .frame(height: 54)
            }
        } else {
            ScrollView {
                VStack(spacing: 10) {
                    CSLineChartCard(title: "Engine RPM", values: vm.rpmHistory, color: CSTheme.brandBlue, unit: "rpm")
                    CSLineChartCard(title: "Vehicle Speed", values: vm.speedHistory, color: CSTheme.cyanAccent, unit: vm.settings.speedUnit.rawValue)
                    CSLineChartCard(title: "Calculated Boost", values: vm.boostHistory, color: CSTheme.warningAmber, unit: "psi")
                    CSLineChartCard(title: "Coolant & Oil Temperature", values: vm.coolantHistory, secondaryValues: vm.oilTempHistory, color: CSTheme.connectGreen, secondaryColor: Color(red: 0.96, green: 0.32, blue: 0.12), unit: "°C")
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Trip Computer").font(.system(size: 14, weight: .bold)).foregroundColor(.white)
                            Spacer()
                            Button("Reset") {
                                vm.tripComputer.reset()
                                vm.calculatedEngine.resetTrip()
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(CSTheme.brandBlue)
                        }
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            CSDigitalTile(title: "DISTANCE", value: String(format: "%.2f", distConv.value), unit: distConv.unit, accent: .white, hudMirrored: vm.settings.hudMirrored)
                            CSDigitalTile(title: "AVG SPEED", value: String(format: "%.1f", avgSpdConv.value), unit: avgSpdConv.unit, accent: CSTheme.cyanAccent, hudMirrored: vm.settings.hudMirrored)
                            CSDigitalTile(title: "MAX SPEED", value: String(format: "%.1f", maxSpdConv.value), unit: maxSpdConv.unit, accent: CSTheme.warningAmber, hudMirrored: vm.settings.hudMirrored)
                            CSDigitalTile(title: "AVG FUEL", value: String(format: "%.1f", fuelConv.value), unit: fuelConv.unit, accent: CSTheme.connectGreen, hudMirrored: vm.settings.hudMirrored)
                        }
                    }
                    .padding(12)
                    .csCard()
                }
            }
        }
    }

    // MARK: - Page 4: Responsive Digital Table (2x6 Portrait / 4x3 Landscape)

    @ViewBuilder
    private func digitalTablePage(size: CGSize) -> some View {
        let speedConv = vm.formattedValue(vm.liveValues[0x0D] ?? 0, unitCode: 1)
        let rpm = vm.liveValues[0x0C] ?? 0
        let coolantConv = vm.formattedValue(vm.liveValues[0x05] ?? 0, unitCode: 15)
        let oilConv = vm.formattedValue(customVal(matching: "Engine oil temperature") ?? 0, unitCode: 15)
        let boostRawKpa = (vm.liveValues[0x0B] ?? 101.325) - (vm.liveValues[0x33] ?? 101.325)
        let boostConv = vm.formattedValue(boostRawKpa, unitCode: 5)
        let iatConv = vm.formattedValue(vm.liveValues[0x0F] ?? 0, unitCode: 15)
        let throttle = vm.liveValues[0x11] ?? 0
        let load = vm.liveValues[0x04] ?? 0
        let timing = vm.liveValues[0x0E] ?? 0
        let powerHp = vm.calculatedSnapshot.valuesByName["Calculated instant power (hp)"] ?? 0
        let fuelLevel = customVal(matching: "Fuel Level") ?? vm.liveValues[0x2F] ?? 0
        let odometerConv = vm.formattedValue(customVal(matching: "Odometer") ?? 0, unitCode: 3)

        let wide = isLandscape || size.width > size.height
        let cols = wide ? 4 : 2
        let rows = wide ? 3 : 6

        let tiles: [(String, String, String, Color)] = [
            ("SPEED", String(format: "%.0f", speedConv.value), speedConv.unit, CSTheme.cyanAccent),
            ("ENGINE RPM", String(format: "%.0f", rpm), "rpm", CSTheme.brandBlue),
            ("BOOST", String(format: "%.1f", boostConv.value), boostConv.unit, CSTheme.warningAmber),
            ("COOLANT TEMP", String(format: "%.0f", coolantConv.value), coolantConv.unit, CSTheme.connectGreen),
            ("OIL TEMP", String(format: "%.0f", oilConv.value), oilConv.unit, Color(red: 0.67, green: 0.28, blue: 0.74)),
            ("INTAKE AIR", String(format: "%.0f", iatConv.value), iatConv.unit, CSTheme.cyanAccent),
            ("THROTTLE", String(format: "%.1f", throttle), "%", .white),
            ("ENGINE LOAD", String(format: "%.1f", load), "%", CSTheme.indigoAccent),
            ("TIMING ADV", String(format: "%.1f", timing), "°", .white),
            ("EST. POWER", String(format: "%.1f", powerHp), "hp", CSTheme.disconnectRed),
            ("FUEL LEVEL", String(format: "%.1f", fuelLevel), "%", CSTheme.warningAmber),
            ("ODOMETER", String(format: "%.0f", odometerConv.value), odometerConv.unit, CSTheme.textSecondary)
        ]

        VStack(spacing: 8) {
            ForEach(0..<rows, id: \.self) { r in
                HStack(spacing: 8) {
                    ForEach(0..<cols, id: \.self) { c in
                        let idx = r * cols + c
                        if idx < tiles.count {
                            let item = tiles[idx]
                            CSDigitalTile(title: item.0, value: item.1, unit: item.2, accent: item.3, hudMirrored: vm.settings.hudMirrored)
                        }
                    }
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

// MARK: - Car Scanner Line Chart Card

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
                    .foregroundColor(.white)
                Spacer()
                if let minV = values.min(), let maxV = values.max(), let last = values.last {
                    Text(String(format: "Min %.1f • Max %.1f • %.1f %@", minV, maxV, last, unit))
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundColor(color)
                }
            }

            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(red: 0.05, green: 0.07, blue: 0.10))

                    Path { p in
                        for row in 1...3 {
                            let y = geo.size.height * CGFloat(row) / 4.0
                            p.move(to: CGPoint(x: 0, y: y))
                            p.addLine(to: CGPoint(x: geo.size.width, y: y))
                        }
                        for col in 1...4 {
                            let x = geo.size.width * CGFloat(col) / 5.0
                            p.move(to: CGPoint(x: x, y: 0))
                            p.addLine(to: CGPoint(x: x, y: geo.size.height))
                        }
                    }
                    .stroke(Color.white.opacity(0.07), lineWidth: 1)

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
