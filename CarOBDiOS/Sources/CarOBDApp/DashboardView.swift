import SwiftUI
import CarOBDCore

struct DashboardView: View {
    @EnvironmentObject var vm: OBDViewModel
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Binding var selectedPage: Int
    var onToggleFullscreen: (() -> Void)? = nil

    @State private var canvasWidgets: [DashboardCanvasWidget] = DashboardCanvasStore.loadWidgets()
    @State private var theme: DashboardTheme = DashboardCanvasStore.loadTheme()
    @State private var chartSlots: [ChartMetricOption] = ChartMetricOption.loadSlots()
    @State private var editingChartSlot: Int? = nil
    @State private var showChartPicker = false

    private var isLandscape: Bool { verticalSizeClass == .compact }

    var body: some View {
        GeometryReader { rootGeo in
            let isWide = isLandscape || rootGeo.size.width > rootGeo.size.height

            ZStack {
                CSTheme.background
                    .ignoresSafeArea()
                RadialGradient(
                    colors: [
                        CSTheme.amber.opacity(CSTheme.isLight ? 0.05 : 0.09),
                        Color.clear
                    ],
                    center: .top,
                    startRadius: 20,
                    endRadius: 520
                )
                .ignoresSafeArea()

                VStack(spacing: 0) {
                    TabView(selection: $selectedPage) {
                        GeometryReader { geo in
                            infotainmentGaugeGrid(size: geo.size)
                                .padding(geo.size.height <= 420 ? 5 : (isWide ? 8 : 10))
                        }
                        .tag(0)

                        GeometryReader { geo in
                            primaryOnePlusFourPage(size: geo.size)
                                .padding(geo.size.height <= 420 ? 5 : 8)
                        }
                        .tag(1)

                        GeometryReader { geo in
                            chartsAndTripPage(size: geo.size)
                                .padding(geo.size.height <= 420 ? 5 : 8)
                        }
                        .tag(2)

                        ScrollView {
                            FreeformDashboardCanvas(widgets: $canvasWidgets, theme: $theme)
                                .padding(10)
                        }
                        .simultaneousGesture(pageSwipeGesture)
                        .tag(3)
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .animation(.easeInOut(duration: 0.22), value: selectedPage)
                    .onTapGesture(count: 2) {
                        onToggleFullscreen?()
                    }
                    .onAppear { reportSensorDemand() }
                    .onDisappear { vm.reportSensorDemand(SensorPollDemand()) }
                    .onChange(of: selectedPage) { _ in reportSensorDemand() }
                    .onChange(of: canvasWidgets) { _ in reportSensorDemand() }
                    .onChange(of: chartSlots) { _ in reportSensorDemand() }
                }
            }
        }
    }

    /// Horizontal swipe that advances the live-page TabView. Needed on pages
    /// whose inner ScrollView would otherwise swallow the paging gesture.
    private var pageSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 40)
            .onEnded { value in
                let h = value.translation.width
                let v = value.translation.height
                guard abs(h) > 60, abs(h) > abs(v) * 1.6 else { return }
                let next = selectedPage + (h < 0 ? 1 : -1)
                guard (0...3).contains(next) else { return }
                CSHaptics.tap()
                withAnimation(.easeInOut(duration: 0.22)) { selectedPage = next }
            }
    }

    // MARK: - Page 0: 6x2 Landscape / 2x6 Portrait Infotainment Grid

    @ViewBuilder
    private func infotainmentGaugeGrid(size: CGSize) -> some View {
        let speedConv = vm.formattedValue(vm.uiLiveValues[0x0D] ?? 0, unitCode: 1)
        let rpm = vm.uiLiveValues[0x0C] ?? 0
        let load = vm.uiLiveValues[0x04] ?? 0
        let throttle = vm.uiLiveValues[0x11] ?? 0
        let coolantConv = vm.formattedValue(vm.uiLiveValues[0x05] ?? 0, unitCode: 15)
        let voltage = vm.uiLiveValues[0x42] ?? customVal(matching: "Battery voltage") ?? 0
        let oilTempConv = vm.formattedValue(customVal(matching: "Engine oil temperature") ?? vm.uiLiveValues[0x5C] ?? 0, unitCode: 15)
        let iatConv = vm.formattedValue(vm.uiLiveValues[0x0F] ?? 0, unitCode: 15)
        let baroRawKpa = vm.uiLiveValues[0x33] ?? 101.325
        let baroConv = vm.formattedValue(baroRawKpa, unitCode: 5)
        let boostRawKpa = (vm.uiLiveValues[0x0B] ?? 101.325) - baroRawKpa
        let boostConv = vm.formattedValue(boostRawKpa, unitCode: 5)
        let fuelRate = vm.calculatedSnapshot.valuesByName["Calculated instant fuel rate (L/h)"] ?? 0
        let econKmL = vm.calculatedSnapshot.valuesByName["Calculated instant economy (km/L)"] ?? 0

        let wide = isLandscape || size.width > size.height

        let tSpeed = WRRadialGaugeTile(title: "Speed", value: speedConv.value, minValue: 0, maxValue: vm.settings.speedUnit == .kmh ? 220 : 140, unit: speedConv.unit, format: "%.0f", iconName: "speedometer", isActive: selectedPage == 0)
        let tRPM = WRRadialGaugeTile(title: "RPM", value: rpm, minValue: 0, maxValue: 7000, unit: "rpm", format: "%.0f", iconName: "flame.fill", isActive: selectedPage == 0)
        let tLoad = WRRadialGaugeTile(title: "Load", value: load, minValue: 0, maxValue: 100, unit: "%", format: "%.0f", iconName: "gauge", isActive: selectedPage == 0)
        let tThrottle = WRRadialGaugeTile(title: "Throttle", value: throttle, minValue: 0, maxValue: 100, unit: "%", format: "%.0f", iconName: "slider.horizontal.3", isActive: selectedPage == 0)
        let tCoolant = WRAreaSparkTile(title: "Coolant", valueText: String(format: "%.0f", coolantConv.value), unit: coolantConv.unit, iconName: "thermometer", history: vm.uiCoolantHistory)
        let tVoltage = WRRadialGaugeTile(title: "Voltage", value: voltage, minValue: 9, maxValue: 16, unit: "V", format: "%.1f", iconName: "bolt.fill", isActive: selectedPage == 0)

        let tOilTemp = WRRadialGaugeTile(title: "Oil Temp", value: oilTempConv.value, minValue: 0, maxValue: vm.settings.temperatureUnit == .celsius ? 150 : 300, unit: oilTempConv.unit, format: "%.0f", iconName: "drop.fill", isActive: selectedPage == 0)
        // Fuel metrics are derived — they read 0 until a fuel-rate/level PID
        // responds. Show "--" instead of a fake 0.0 so the tile stays honest.
        let fuelRateText = fuelRate > 0.05 ? String(format: "%.1f", fuelRate) : "--"
        let econKmLText = econKmL > 0.05 ? String(format: "%.1f", econKmL) : "--"
        let avgL100 = vm.tripComputer.avgLPer100Km
        let avgKmL = avgL100 > 0.05 ? 100.0 / avgL100 : 0
        let avgKmLText = avgL100 > 0.05 ? String(format: "%.1f", avgKmL) : "--"
        let tFuelBars = WRGroupedBarTile(title: "Fuel", headerIcon: "fuelpump.fill", items: [
            WRBarMetricItem(icon: "drop.fill", valueText: fuelRateText, unit: "L/h", ratio: fuelRate / 18.0),
            WRBarMetricItem(icon: "leaf.fill", valueText: econKmLText, unit: "km/L", ratio: econKmL / 28.0),
            WRBarMetricItem(icon: "gauge", valueText: avgKmLText, unit: "km/L", ratio: avgKmL / 28.0)
        ])
        let mapRawKpa = vm.uiLiveValues[0x0B] ?? 0
        let mapConv = vm.formattedValue(mapRawKpa, unitCode: 5)
        let tAirBars = WRGroupedBarTile(title: "Air", headerIcon: "wind", items: [
            WRBarMetricItem(icon: "gauge", valueText: String(format: "%.1f", mapConv.value), unit: mapConv.unit, ratio: mapRawKpa / 120.0),
            WRBarMetricItem(icon: "barometer", valueText: String(format: "%.0f", baroConv.value), unit: baroConv.unit, ratio: baroRawKpa / 120.0),
            WRBarMetricItem(icon: "thermometer", valueText: String(format: "%.0f", iatConv.value), unit: iatConv.unit, ratio: (iatConv.value + 10) / 80.0)
        ])
        let tIntake = WRAreaSparkTile(title: "Intake", valueText: String(format: "%.0f", iatConv.value), unit: iatConv.unit, iconName: "thermometer.sun", history: vm.uiSensorHistories["STD_0F"] ?? [])
        let tBoost = WRRadialGaugeTile(title: "Boost", value: boostConv.value, minValue: vm.settings.pressureUnit == .psi ? -15 : -100, maxValue: vm.settings.pressureUnit == .psi ? 26 : 180, unit: boostConv.unit, format: "%.1f", iconName: "gauge", isActive: selectedPage == 0)

        if wide {
            let gap: CGFloat = size.height <= 360 ? 5 : 8
            VStack(spacing: gap) {
                HStack(spacing: gap) { tSpeed; tRPM; tLoad; tThrottle; tCoolant; tVoltage }
                HStack(spacing: gap) { tOilTemp; tFuelBars; tAirBars; tIntake; tBoost }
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
                    tOilTemp.frame(height: 155)
                    tFuelBars.frame(height: 155)
                    tAirBars.frame(height: 155)
                    tIntake.frame(height: 155)
                    tBoost.frame(height: 155)
                }
            }
        }
    }

    // MARK: - Page 1: Hyundai N Mode Track Layout

    @ViewBuilder
    private func primaryOnePlusFourPage(size: CGSize) -> some View {
        let rpm = vm.uiLiveValues[0x0C] ?? 0
        let speedConv = vm.formattedValue(vm.uiLiveValues[0x0D] ?? 0, unitCode: 1)
        let throttle = vm.uiLiveValues[0x11] ?? 0
        let oilTempConv = vm.formattedValue(customVal(matching: "Engine oil temperature") ?? vm.uiLiveValues[0x5C] ?? 0, unitCode: 15)
        let coolantConv = vm.formattedValue(vm.uiLiveValues[0x05] ?? 0, unitCode: 15)
        let load = vm.uiLiveValues[0x04] ?? 0
        let baroRawKpa = vm.uiLiveValues[0x33] ?? 101.325
        let boostRawKpa = (vm.uiLiveValues[0x0B] ?? 101.325) - baroRawKpa
        let boostConv = vm.formattedValue(boostRawKpa, unitCode: 5)
        let gearNum = Int((customVal(matching: "Current Gear") ?? 0).rounded())
        let gearLabel = gearNum <= 0 ? "N" : "\(gearNum)"
        let wide = isLandscape || size.width > size.height

        let leftCol = VStack(spacing: 8) {
            nTrackCard(title: "Throttle", value: String(format: "%.0f", throttle), unit: "%", ratio: throttle / 100.0)
            nTrackCard(title: "Oil Temp.", value: String(format: "%.0f", oilTempConv.value), unit: oilTempConv.unit, ratio: oilTempConv.value / 150.0)
            nTrackCard(title: "Engine Temp.", value: String(format: "%.0f", coolantConv.value), unit: coolantConv.unit, ratio: coolantConv.value / 130.0)
        }

        let centerTop = nTrackRPMCard(
            rpm: rpm,
            speedText: String(format: "%.0f", speedConv.value),
            speedUnit: speedConv.unit,
            gearLabel: gearLabel,
            gearNum: gearNum
        )

        let centerBottom = TimelineView(.periodic(from: .now, by: 0.1)) { context in
            let elapsed = vm.currentDriveTimerElapsed(at: context.date)
            let mins = Int(elapsed) / 60
            let secs = elapsed.truncatingRemainder(dividingBy: 60)
            let formatted = String(format: "%02d:%05.2f", mins, secs)
            let title: String = {
                if vm.driveTimerUserPaused { return "Drive timer • Paused" }
                if !vm.isEngineRunning { return "Drive timer • Engine Off" }
                return "Drive timer"
            }()

            nTrackCard(
                title: title,
                value: formatted,
                unit: "s"
            )
            .contentShape(Rectangle())
            .onTapGesture {
                CSHaptics.tap()
                vm.toggleDriveTimerPause()
            }
            .onLongPressGesture(minimumDuration: 0.5) {
                CSHaptics.medium()
                vm.resetDriveTimer()
            }
        }

        let rightTop = nTrackNShowcaseCard()

        let rightBottom = nTrackCard(
            title: "Boost",
            value: String(format: "%.1f", boostConv.value),
            unit: boostConv.unit,
            ratio: (boostRawKpa + 50.0) / 170.0
        )

        if wide {
            HStack(spacing: 8) {
                leftCol
                    .frame(width: max(140, (size.width - 16) * 0.24))
                VStack(spacing: 8) {
                    centerTop
                    centerBottom.frame(height: max(78, (size.height - 8) * 0.30))
                }
                .frame(maxWidth: .infinity)
                VStack(spacing: 8) {
                    rightTop
                    rightBottom.frame(height: max(78, (size.height - 8) * 0.30))
                }
                .frame(width: max(160, (size.width - 16) * 0.31))
            }
        } else {
            ScrollView {
                VStack(spacing: 8) {
                    centerTop.frame(height: 190)
                    HStack(spacing: 8) {
                        nTrackCard(title: "Throttle", value: String(format: "%.0f", throttle), unit: "%").frame(height: 92)
                        nTrackCard(title: "Engine load", value: String(format: "%.0f", load), unit: "%").frame(height: 92)
                    }
                    HStack(spacing: 8) {
                        nTrackCard(title: "Oil Temp.", value: String(format: "%.0f", oilTempConv.value), unit: oilTempConv.unit).frame(height: 92)
                        nTrackCard(title: "Engine Temp.", value: String(format: "%.0f", coolantConv.value), unit: coolantConv.unit).frame(height: 92)
                    }
                    HStack(spacing: 8) {
                        rightTop.frame(height: 96)
                        centerBottom.frame(height: 96)
                    }
                }
            }
        }
    }

    private func nTrackBackground() -> some View {
        ZStack {
            CSTheme.isLight ? CSTheme.surface : Color(red: 0.03, green: 0.035, blue: 0.05)
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                LinearGradient(
                    colors: [
                        Color.clear,
                        CSTheme.amber.opacity(CSTheme.isLight ? 0.16 : 0.34)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 160)
            }
        }
    }

    private func nTrackCard(title: String, value: String, unit: String, ratio: Double? = nil) -> some View {
        let accent = CSTheme.amber
        let titleColor = CSTheme.isLight ? CSTheme.textPrimary : Color.white
        return VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(CSTheme.headFont(size: 12.5, weight: .bold))
                .italic()
                .foregroundColor(titleColor)
            Spacer(minLength: 2)
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Spacer()
                Text(value)
                    .font(CSTheme.headFont(size: 32, weight: .bold))
                    .italic()
                    .monospacedDigit()
                    .foregroundColor(titleColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(unit)
                    .font(CSTheme.textFont(size: 13, weight: .bold))
                    .italic()
                    .foregroundColor(titleColor.opacity(0.82))
            }
            if let r = ratio {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 1.5).fill(titleColor.opacity(0.10))
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(LinearGradient(colors: [accent.opacity(0.4), accent], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(3, geo.size.width * min(1.0, max(0.0, r))))
                            .animation(.spring(response: 0.34, dampingFraction: 0.85), value: r)
                    }
                }
                .frame(height: 3)
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(nTrackBackground())
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(CSTheme.isLight ? 0.65 : 0.18), accent.opacity(0.38)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: Color.black.opacity(CSTheme.isLight ? 0.06 : 0.40), radius: 8, x: 0, y: 4)
    }

    private func nTrackRPMCard(rpm: Double, speedText: String, speedUnit: String, gearLabel: String, gearNum: Int) -> some View {
        let maxRpm = 8000.0
        let rpmRatio = min(1.0, max(0.0, rpm / maxRpm))
        let accent = CSTheme.amber
        let nRed = Color(red: 0.95, green: 0.24, blue: 0.22)
        let titleColor = CSTheme.isLight ? CSTheme.textPrimary : Color.white

        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                // Tick-marked RPM Scale 0..8 with redline
                VStack(spacing: 2) {
                    HStack {
                        ForEach([0, 2, 4, 6, 8], id: \.self) { mark in
                            Text("\(mark)")
                                .font(CSTheme.headFont(size: 11, weight: .bold))
                                .italic()
                                .foregroundColor(mark >= 7 ? nRed : titleColor)
                            if mark < 8 { Spacer() }
                        }
                    }
                    HStack(spacing: 0) {
                        ForEach(0...16, id: \.self) { i in
                            Rectangle()
                                .fill(i >= 13 ? nRed : titleColor.opacity(0.75))
                                .frame(width: i % 2 == 0 ? 1.5 : 1, height: i % 4 == 0 ? 7 : 4)
                            if i < 16 { Spacer(minLength: 0) }
                        }
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(titleColor.opacity(0.10))
                            RoundedRectangle(cornerRadius: 2)
                                .fill(
                                    LinearGradient(
                                        colors: [accent.opacity(0.85), rpm > 6400 ? nRed : titleColor],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: max(4, geo.size.width * rpmRatio))
                                .shadow(color: accent.opacity(0.45), radius: 4, x: 0, y: 0)
                                .animation(.spring(response: 0.30, dampingFraction: 0.88), value: rpmRatio)
                        }
                    }
                    .frame(height: 14)
                }

                Spacer(minLength: 4)

                HStack(alignment: .lastTextBaseline, spacing: 16) {
                    Spacer()
                    HStack(alignment: .lastTextBaseline, spacing: 3) {
                        Text(speedText)
                            .font(CSTheme.headFont(size: 40, weight: .bold))
                            .italic()
                            .monospacedDigit()
                            .foregroundColor(titleColor)
                        Text(speedUnit)
                            .font(CSTheme.textFont(size: 13, weight: .semibold))
                            .italic()
                            .foregroundColor(titleColor.opacity(0.8))
                    }
                    Text(gearLabel)
                        .font(CSTheme.headFont(size: 48, weight: .bold))
                        .italic()
                        .foregroundColor(gearNum > 0 ? accent : titleColor)
                    Spacer()
                }
            }

            // Vertical 6..1 shift/gear dots
            VStack(spacing: 5) {
                ForEach((1...6).reversed(), id: \.self) { g in
                    HStack(spacing: 3) {
                        if g == 6 || g == 1 {
                            Text("\(g)")
                                .font(CSTheme.headFont(size: 8.5, weight: .bold))
                                .foregroundColor(titleColor.opacity(0.75))
                        }
                        Circle()
                            .stroke(titleColor.opacity(0.65), lineWidth: 1)
                            .background(Circle().fill(g <= gearNum ? accent : Color.clear))
                            .frame(width: 7, height: 7)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(nTrackBackground())
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(CSTheme.isLight ? 0.65 : 0.18), accent.opacity(0.38)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: Color.black.opacity(CSTheme.isLight ? 0.06 : 0.40), radius: 8, x: 0, y: 4)
    }

    private func nTrackNShowcaseCard() -> some View {
        let accent = CSTheme.amber
        return HStack {
            Spacer()
            Image("HyundaiNLogo")
                .resizable()
                .scaledToFit()
                .frame(maxWidth: 190, maxHeight: 108)
            Spacer()
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(nTrackBackground())
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(CSTheme.isLight ? 0.65 : 0.18), accent.opacity(0.38)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: Color.black.opacity(CSTheme.isLight ? 0.06 : 0.40), radius: 8, x: 0, y: 4)
    }

    // MARK: - Page 2: Live Charts & Trip

    @ViewBuilder
    private func chartsAndTripPage(size: CGSize) -> some View {
        let distConv = vm.formattedValue(vm.tripComputer.distanceKm, unitCode: 3)
        let avgSpdConv = vm.formattedValue(vm.tripComputer.avgSpeedKmh, unitCode: 1)
        let maxSpdConv = vm.formattedValue(vm.tripComputer.maxSpeedKmh, unitCode: 1)
        let fuelConv = vm.formattedValue(vm.tripComputer.avgLPer100Km, unitCode: 22)
        let wide = isLandscape || size.width > size.height

        Group {
            if wide {
                let gap: CGFloat = size.height <= 360 ? 5 : 8
                let bottomH: CGFloat = size.height <= 340 ? 44 : 54
                VStack(spacing: gap) {
                    HStack(spacing: gap) {
                        chartSlotCard(0)
                        chartSlotCard(1)
                    }
                    HStack(spacing: gap) {
                        chartSlotCard(2)
                        chartSlotCard(3)
                    }
                    HStack(spacing: gap) {
                        CSDigitalTile(title: "DISTANCE", value: String(format: "%.2f", distConv.value), unit: distConv.unit, accent: CSTheme.textPrimary)
                        CSDigitalTile(title: "AVG SPEED", value: String(format: "%.1f", avgSpdConv.value), unit: avgSpdConv.unit, accent: CSTheme.cyanAccent)
                        CSDigitalTile(title: "MAX SPEED", value: String(format: "%.1f", maxSpdConv.value), unit: maxSpdConv.unit, accent: CSTheme.amber)
                        CSDigitalTile(title: "AVG FUEL", value: fuelConv.value > 0.05 ? String(format: "%.1f", fuelConv.value) : "--", unit: fuelConv.unit, accent: CSTheme.connectGreen)
                    }
                    .frame(height: bottomH)
                }
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        chartSlotCard(0)
                        chartSlotCard(1)
                        chartSlotCard(2)
                        chartSlotCard(3)
                    }
                }
            }
        }
        // Pages embedding a vertical ScrollView (Charts, Custom canvas) have
        // their pan gesture swallow the TabView's horizontal page-swipe.
        // Handle clearly-horizontal drags here (simultaneously, so vertical
        // scrolling still works) and advance the page selection manually.
        .simultaneousGesture(pageSwipeGesture)
        .confirmationDialog("Replace Chart", isPresented: $showChartPicker, titleVisibility: .visible) {
            ForEach(ChartMetricOption.allCases.filter { !chartSlots.contains($0) }) { opt in
                Button(opt.title) {
                    if let slot = editingChartSlot, chartSlots.indices.contains(slot) {
                        chartSlots[slot] = opt
                        ChartMetricOption.saveSlots(chartSlots)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func chartSlotCard(_ index: Int) -> some View {
        let opt = chartSlots.indices.contains(index) ? chartSlots[index] : .rpm
        CSLineChartCard(
            title: opt.title,
            values: opt.values(vm: vm),
            secondaryValues: [],
            color: CSTheme.amber,
            secondaryColor: CSTheme.amber.opacity(0.45),
            unit: opt.unit(vm: vm)
        )
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.45) {
            CSHaptics.medium()
            editingChartSlot = index
            showChartPicker = true
        }
    }

    private func customVal(matching substring: String) -> Double? {
        // "Engine oil temperature for variable oil pump" is a different sensor
        // that decodes to -273.15 when unsupported — never let it satisfy an
        // "Engine oil temperature" lookup.
        guard let pid = vm.customPIDs.first(where: {
            $0.name.localizedCaseInsensitiveContains(substring)
                && !$0.name.localizedCaseInsensitiveContains("variable oil pump")
        }) else {
            return nil
        }
        return vm.uiCustomValues[pid.id]
    }

    /// Reports which sensors the currently visible dashboard page consumes so
    /// the polling loop can skip everything else (smart sensor polling).
    private func reportSensorDemand() {
        var stdIDs: Set<UInt8> = []
        var customIDs: Set<String> = []
        func addCustomMatching(_ needles: [String]) {
            for pid in vm.customPIDs {
                for needle in needles where pid.name.localizedCaseInsensitiveContains(needle) {
                    customIDs.insert(pid.id)
                }
            }
        }
        switch selectedPage {
        case 0:
            stdIDs = [0x0D, 0x0C, 0x04, 0x11, 0x05, 0x42, 0x0F, 0x33, 0x0B]
            addCustomMatching(["Engine oil temperature", "Battery voltage"])
        case 1:
            stdIDs = [0x0C, 0x0D, 0x11, 0x05, 0x04, 0x33, 0x0B]
            addCustomMatching(["Engine oil temperature", "Current Gear"])
        case 2:
            for metric in chartSlots { stdIDs.formUnion(metric.requiredStandardIDs) }
            addCustomMatching(["Engine oil temperature"])
        default:
            for widget in canvasWidgets {
                if widget.isStandardPID, let byte = UInt8(widget.pidKey, radix: 16) {
                    stdIDs.insert(byte)
                } else if !widget.isStandardPID && !widget.pidKey.hasPrefix("CALC_") {
                    // CALC_* widgets read calculated sensors whose inputs are
                    // already covered by the core always-on poll set.
                    customIDs.insert(widget.pidKey)
                }
            }
        }
        vm.reportSensorDemand(SensorPollDemand(standardIDs: stdIDs, customIDs: customIDs))
    }
}

private enum ChartMetricOption: String, CaseIterable, Identifiable {
    case rpm, speed, boost, coolant, oilTemp, throttle, load, intake, voltage

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rpm: return "Engine RPM"
        case .speed: return "Vehicle Speed"
        case .boost: return "Calculated Boost"
        case .coolant: return "Coolant Temp"
        case .oilTemp: return "Oil Temp"
        case .throttle: return "Throttle Position"
        case .load: return "Engine Load"
        case .intake: return "Intake Air Temp"
        case .voltage: return "Battery Voltage"
        }
    }

    @MainActor
    func unit(vm: OBDViewModel) -> String {
        switch self {
        case .rpm: return "rpm"
        case .speed: return vm.settings.speedUnit.rawValue
        case .boost: return "psi"
        case .coolant, .oilTemp, .intake: return vm.settings.temperatureUnit.rawValue
        case .throttle, .load: return "%"
        case .voltage: return "V"
        }
    }

    /// Standard Mode 01 PIDs this chart metric reads (custom/virtual metrics
    /// return an empty set — their inputs are covered by the core poll set).
    var requiredStandardIDs: Set<UInt8> {
        switch self {
        case .rpm: return [0x0C]
        case .speed: return [0x0D]
        case .boost: return [0x0B, 0x33]
        case .coolant: return [0x05]
        case .oilTemp: return []
        case .throttle: return [0x11]
        case .load: return [0x04]
        case .intake: return [0x0F]
        case .voltage: return [0x42]
        }
    }

    @MainActor
    func values(vm: OBDViewModel) -> [Double] {
        switch self {
        case .rpm: return vm.uiRpmHistory
        case .speed: return vm.uiSpeedHistory
        case .boost: return vm.uiBoostHistory
        case .coolant: return vm.uiCoolantHistory
        case .oilTemp: return vm.uiOilTempHistory
        case .throttle: return vm.uiThrottleHistory
        case .load: return vm.uiSensorHistories["STD_04"] ?? []
        case .intake: return vm.uiSensorHistories["STD_0F"] ?? []
        case .voltage: return vm.uiSensorHistories["ELM_VOLT"] ?? vm.uiSensorHistories["STD_42"] ?? []
        }
    }

    private static let storageKey = "obd.chartSlots"
    static let defaults: [ChartMetricOption] = [.rpm, .speed, .boost, .coolant]

    static func loadSlots() -> [ChartMetricOption] {
        guard let raw = UserDefaults.standard.stringArray(forKey: storageKey) else { return defaults }
        let parsed = raw.compactMap(ChartMetricOption.init(rawValue:))
        return parsed.count == 4 ? parsed : defaults
    }

    static func saveSlots(_ slots: [ChartMetricOption]) {
        UserDefaults.standard.set(slots.map(\.rawValue), forKey: storageKey)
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
                    .font(CSTheme.textFont(size: 12, weight: .bold))
                    .foregroundColor(CSTheme.textPrimary)
                Spacer()
                if let last = values.last {
                    Text(String(format: "%.1f %@", last, unit))
                        .font(CSTheme.textFont(size: 11, weight: .bold))
                        .monospacedDigit()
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
                    .stroke(CSTheme.textPrimary.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                    if values.count >= 2 {
                        areaPath(values, size: geo.size)
                            .fill(
                                LinearGradient(
                                    colors: [color.opacity(0.32), color.opacity(0.0)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        sparkPath(values, size: geo.size)
                            .stroke(color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                            .animation(.easeOut(duration: 0.16), value: values)

                        if let pt = lastPoint(values, size: geo.size) {
                            Path { p in
                                p.move(to: CGPoint(x: pt.x, y: 4))
                                p.addLine(to: CGPoint(x: pt.x, y: geo.size.height - 4))
                            }
                            .stroke(color.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))

                            Circle()
                                .fill(color.opacity(0.32))
                                .frame(width: 10, height: 10)
                                .position(pt)
                            Circle()
                                .fill(Color.white)
                                .frame(width: 5, height: 5)
                                .overlay(Circle().stroke(color, lineWidth: 1.5))
                                .position(pt)
                        }
                    } else {
                        Text("Start live polling to plot samples...")
                            .font(CSTheme.textFont(size: 11, weight: .regular))
                            .foregroundColor(CSTheme.textSecondary)
                    }

                    if secondaryValues.count >= 2 {
                        sparkPath(secondaryValues, size: geo.size)
                            .stroke(secondaryColor, lineWidth: 1.75)
                    }

                    if let minV = values.min(), let maxV = values.max() {
                        let avgV = values.reduce(0, +) / Double(max(1, values.count))
                        VStack {
                            Spacer()
                            HStack {
                                Text(String(format: "Min %.1f", minV))
                                Spacer()
                                Text(String(format: "Avg %.1f", avgV))
                                Spacer()
                                Text(String(format: "Max %.1f", maxV))
                            }
                            .font(CSTheme.textFont(size: 10, weight: .semibold))
                            .monospacedDigit()
                            .foregroundColor(CSTheme.textSecondary)
                            .padding(.horizontal, 8)
                            .padding(.bottom, 5)
                        }
                    }
                }
            }
            .frame(minHeight: 46)
        }
        .padding(10)
        .csCard()
    }

    private func smoothedValues(_ pts: [Double]) -> [Double] {
        guard pts.count >= 4 else { return pts }
        var cur = pts
        for _ in 0..<3 {
            var next = cur
            for i in 1..<(cur.count - 1) {
                next[i] = cur[i - 1] * 0.25 + cur[i] * 0.5 + cur[i + 1] * 0.25
            }
            cur = next
        }
        let targetCount = 10
        guard cur.count > targetCount else { return cur }
        return (0..<targetCount).map { idx in
            let pos = Double(idx) * Double(cur.count - 1) / Double(targetCount - 1)
            let lo = Int(pos), hi = min(cur.count - 1, lo + 1)
            let t = pos - Double(lo)
            return cur[lo] * (1.0 - t) + cur[hi] * t
        }
    }

    private func chartPoints(_ pts: [Double], size: CGSize) -> [CGPoint] {
        let smooth = smoothedValues(pts)
        let minV = smooth.min() ?? 0
        let maxV = smooth.max() ?? 1
        let span = max(1e-3, maxV - minV)
        let padX: CGFloat = 4
        let usableW = max(1, size.width - padX * 2)
        return smooth.enumerated().map { idx, val in
            let x = padX + usableW * CGFloat(idx) / CGFloat(max(1, smooth.count - 1))
            let y = size.height - ((CGFloat(val - minV) / CGFloat(span)) * (size.height - 16) + 8)
            return CGPoint(x: x, y: y)
        }
    }

    private func lastPoint(_ pts: [Double], size: CGSize) -> CGPoint? {
        chartPoints(pts, size: size).last
    }

    private func areaPath(_ pts: [Double], size: CGSize) -> Path {
        let coords = chartPoints(pts, size: size)
        var path = sparkPath(pts, size: size)
        if let last = coords.last, let first = coords.first {
            path.addLine(to: CGPoint(x: last.x, y: size.height - 4))
            path.addLine(to: CGPoint(x: first.x, y: size.height - 4))
            path.closeSubpath()
        }
        return path
    }

    private func sparkPath(_ pts: [Double], size: CGSize) -> Path {
        let coords = chartPoints(pts, size: size)
        var path = Path()
        guard coords.count >= 2 else { return path }
        path.move(to: coords[0])
        for i in 0..<(coords.count - 1) {
            let p0 = i > 0 ? coords[i - 1] : coords[i]
            let p1 = coords[i]
            let p2 = coords[i + 1]
            let p3 = (i + 2 < coords.count) ? coords[i + 2] : p2
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6.0, y: p1.y + (p2.y - p0.y) / 6.0)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6.0, y: p2.y - (p3.y - p1.y) / 6.0)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        return path
    }
}
