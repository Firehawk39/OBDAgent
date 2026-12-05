import SwiftUI
import CarOBDCore

struct DashboardView: View {
    @EnvironmentObject var vm: OBDViewModel
    @State private var selectedPage = 0
    @State private var pinnedCustomIDs: [String] = DashboardLayoutStore.loadPinnedIDs()
    @State private var canvasWidgets: [DashboardCanvasWidget] = DashboardCanvasStore.loadWidgets()
    @State private var theme: DashboardTheme = DashboardCanvasStore.loadTheme()
    @State private var showPinPicker = false

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                topControlBar

                Picker("Page", selection: $selectedPage) {
                    Text("Cockpit").tag(0)
                    Text("7DCT").tag(1)
                    Text("Charts").tag(2)
                    Text("Grid").tag(3)
                    Text("Canvas").tag(4)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, 8)

                ScrollView {
                    Group {
                        switch selectedPage {
                        case 0: cockpitPage
                        case 1: dctAndChassisPage
                        case 2: chartsAndTripPage
                        case 3: customGridPage
                        default: FreeformDashboardCanvas(widgets: $canvasWidgets, theme: $theme)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 20)
                }
                .scaleEffect(x: 1, y: vm.settings.hudMirrored ? -1 : 1)
                .background(vm.settings.hudMirrored ? Color.black : theme.canvasBackground)
            }
            .navigationTitle("Dashboard")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showPinPicker) {
                PinPIDSheet(pinnedIDs: $pinnedCustomIDs)
            }
        }
        .navigationViewStyle(.stack)
    }

    private var topControlBar: some View {
        HStack(spacing: 12) {
            Button {
                vm.toggleDashboardPolling()
            } label: {
                Label(vm.isDashboardPolling ? "Stop" : "Start Live", systemImage: vm.isDashboardPolling ? "stop.circle.fill" : "play.circle.fill")
                    .font(.subheadline.weight(.semibold))
            }
            .disabled(!vm.isConnected)

            Spacer()

            if vm.isDashboardPolling && vm.lastPollCycleMs > 0 {
                Text("\(vm.lastPollCycleMs) ms")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundColor(vm.lastPollCycleMs < 200 ? .green : .orange)
            }

            Button {
                if vm.isRecordingCSV {
                    vm.stopCSVRecording()
                } else {
                    vm.startCSVRecording()
                }
            } label: {
                Label(vm.isRecordingCSV ? "Rec (\(vm.recordedSampleCount))" : "CSV", systemImage: vm.isRecordingCSV ? "record.circle.fill" : "record.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(vm.isRecordingCSV ? .red : .primary)
            }
            .disabled(!vm.isConnected && !vm.isRecordingCSV)

            Button {
                vm.updateSettings { $0.hudMirrored.toggle() }
            } label: {
                Text("HUD")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(vm.settings.hudMirrored ? Color.green.opacity(0.25) : Color.secondary.opacity(0.15))
                    .cornerRadius(6)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    // MARK: - Page 1: Primary Cockpit Gauges

    private var cockpitPage: some View {
        let rpm = vm.liveValues[0x0C] ?? 0
        let speedConv = vm.formattedValue(vm.liveValues[0x0D] ?? 0, unitCode: 1)
        let coolantConv = vm.formattedValue(vm.liveValues[0x05] ?? 0, unitCode: 15)
        let oilTempRaw = customVal(matching: "Engine oil temperature") ?? 0
        let oilConv = vm.formattedValue(oilTempRaw, unitCode: 15)
        let boostRaw = customVal(matching: "boost throttle valve - actual") ?? 0
        let boostConv = vm.formattedValue(boostRaw, unitCode: 69)
        let batt = customVal(matching: "Battery voltage") ?? 0

        let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        return LazyVGrid(columns: columns, spacing: 12) {
            CircularGaugeCard(title: "Engine RPM", value: rpm, maxValue: 7000, unit: "rpm", format: "%.0f", accent: .blue, hud: vm.settings.hudMirrored)
            CircularGaugeCard(title: "Speed", value: speedConv.value, maxValue: vm.settings.speedUnit == .kmh ? 220 : 140, unit: speedConv.unit, format: "%.0f", accent: .cyan, hud: vm.settings.hudMirrored)
            CircularGaugeCard(title: "Boost Pressure", value: boostConv.value, maxValue: vm.settings.pressureUnit == .psi ? 36 : (vm.settings.pressureUnit == .bar ? 2.5 : 250), unit: boostConv.unit, format: "%.1f", accent: .orange, hud: vm.settings.hudMirrored)
            CircularGaugeCard(title: "Coolant Temp", value: coolantConv.value, maxValue: vm.settings.temperatureUnit == .celsius ? 130 : 265, unit: coolantConv.unit, format: "%.0f", accent: .teal, hud: vm.settings.hudMirrored)
            CircularGaugeCard(title: "Oil Temp", value: oilConv.value, maxValue: vm.settings.temperatureUnit == .celsius ? 140 : 285, unit: oilConv.unit, format: "%.0f", accent: .purple, hud: vm.settings.hudMirrored)
            CircularGaugeCard(title: "Battery", value: batt, maxValue: 16.0, unit: "V", format: "%.2f", accent: .green, hud: vm.settings.hudMirrored)
        }
    }

    // MARK: - Page 2: 7DCT & ABS Chassis

    private var dctAndChassisPage: some View {
        let curGear = Int((customVal(matching: "Current Gear") ?? 0).rounded())
        let nextGear = Int((customVal(matching: "Next Gear") ?? 0).rounded())
        let oddGear = Int((customVal(matching: "Odd shaft Gear") ?? 0).rounded())
        let evenGear = Int((customVal(matching: "Even shaft Gear") ?? 0).rounded())
        let c1Temp = customVal(matching: "Clutch #1 Temperature") ?? 0
        let c2Temp = customVal(matching: "Clutch #2 Temperature") ?? 0
        let c1Conv = vm.formattedValue(c1Temp, unitCode: 15)
        let c2Conv = vm.formattedValue(c2Temp, unitCode: 15)
        let s1Rpm = customVal(matching: "Input Shaft 1 RPM") ?? 0
        let s2Rpm = customVal(matching: "Input Shaft 2 RPM") ?? 0
        let c2Slip = customVal(matching: "Clutch #2 Slip") ?? 0
        let torque = customVal(matching: "Engine torque") ?? 0

        let fl = vm.formattedValue(customVal(matching: "Front left wheel speed") ?? 0, unitCode: 1)
        let fr = vm.formattedValue(customVal(matching: "Front right wheel speed") ?? 0, unitCode: 1)
        let rl = vm.formattedValue(customVal(matching: "Rear left wheel speed") ?? 0, unitCode: 1)
        let rr = vm.formattedValue(customVal(matching: "Rear right wheel speed") ?? 0, unitCode: 1)

        return VStack(spacing: 14) {
            VStack(spacing: 10) {
                HStack {
                    VStack(alignment: .leading) {
                        Text("7DCT Transmission (7E1)")
                            .font(.headline)
                        Text("Odd: \(gearStr(oddGear))  •  Even: \(gearStr(evenGear))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text(gearStr(curGear))
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .foregroundColor(.accentColor)
                        Text("Next: \(gearStr(nextGear))")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }

                ThermalBarRow(label: "Clutch #1 Temp", tempC: c1Temp, displayText: c1Conv.text)
                ThermalBarRow(label: "Clutch #2 Temp", tempC: c2Temp, displayText: c2Conv.text)

                HStack {
                    MetricPill(title: "Shaft 1", value: String(format: "%.0f rpm", s1Rpm))
                    MetricPill(title: "Shaft 2", value: String(format: "%.0f rpm", s2Rpm))
                    MetricPill(title: "C2 Slip", value: String(format: "%.0f rpm", c2Slip))
                    MetricPill(title: "Torque", value: String(format: "%.0f%%", torque))
                }
            }
            .padding()
            .background(Color(UIColor.secondarySystemGroupedBackground))
            .cornerRadius(14)

            VStack(alignment: .leading, spacing: 10) {
                Text("ABS Wheel Speeds (7D1)")
                    .font(.headline)
                HStack {
                    MetricPill(title: "FL", value: fl.text)
                    MetricPill(title: "FR", value: fr.text)
                    MetricPill(title: "RL", value: rl.text)
                    MetricPill(title: "RR", value: rr.text)
                }
            }
            .padding()
            .background(Color(UIColor.secondarySystemGroupedBackground))
            .cornerRadius(14)
        }
    }

    // MARK: - Page 3: Rolling Charts & Trip

    private var chartsAndTripPage: some View {
        let distConv = vm.formattedValue(vm.tripComputer.distanceKm, unitCode: 3)
        let avgSpdConv = vm.formattedValue(vm.tripComputer.avgSpeedKmh, unitCode: 1)
        let maxSpdConv = vm.formattedValue(vm.tripComputer.maxSpeedKmh, unitCode: 1)
        let fuelConv = vm.formattedValue(vm.tripComputer.avgLPer100Km, unitCode: 22)

        return VStack(spacing: 14) {
            SparklineCard(title: "Engine RPM", values: vm.rpmHistory, color: .blue, unit: "rpm")
            SparklineCard(title: "Boost Pressure", values: vm.boostHistory, color: .orange, unit: "hPa")
            SparklineCard(title: "Clutch #1 & #2 Temp", values: vm.clutch1History, secondaryValues: vm.clutch2History, color: .red, unit: "°C")

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Trip Computer")
                        .font(.headline)
                    Spacer()
                    Button("Reset") { vm.tripComputer.reset() }
                        .font(.caption)
                }
                HStack {
                    MetricPill(title: "Distance", value: distConv.text)
                    MetricPill(title: "Avg Speed", value: avgSpdConv.text)
                    MetricPill(title: "Max Speed", value: maxSpdConv.text)
                    MetricPill(title: "Avg Fuel", value: fuelConv.text)
                }
            }
            .padding()
            .background(Color(UIColor.secondarySystemGroupedBackground))
            .cornerRadius(14)
        }
    }

    // MARK: - Page 4: Customizable Pinned Grid

    private var customGridPage: some View {
        let pinnedPIDs = vm.customPIDs.filter { pinnedCustomIDs.contains($0.id) }
        let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
        return VStack(spacing: 12) {
            HStack {
                Text("Pinned Widgets (\(pinnedPIDs.count))")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button {
                    showPinPicker = true
                } label: {
                    Label("Choose PIDs", systemImage: "plus.circle.fill")
                        .font(.subheadline)
                }
            }

            if pinnedPIDs.isEmpty {
                Text("Tap 'Choose PIDs' to pin any ECM, 7DCT, ABS, or Cluster sensor to your custom dashboard.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 24)
            } else {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(pinnedPIDs) { pid in
                        let raw = vm.customValues[pid.id] ?? 0
                        let conv = vm.formattedValue(raw, unitCode: pid.units)
                        let maxVal = max(conv.value, pid.maximum ?? 100)
                        CircularGaugeCard(
                            title: pid.shortName ?? pid.name,
                            value: conv.value,
                            maxValue: maxVal > 0 ? maxVal : 100,
                            unit: conv.unit,
                            format: "%.1f",
                            accent: .indigo,
                            hud: vm.settings.hudMirrored
                        )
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

    private func gearStr(_ g: Int) -> String {
        switch g {
        case -1: return "R"
        case 0: return "N/P"
        default: return "G\(g)"
        }
    }
}

private struct CircularGaugeCard: View {
    let title: String
    let value: Double
    let maxValue: Double
    let unit: String
    let format: String
    let accent: Color
    let hud: Bool

    var body: some View {
        let progress = max(0, min(1, maxValue > 0 ? value / maxValue : 0))
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .trim(from: 0.15, to: 0.85)
                    .stroke(Color.secondary.opacity(0.2), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(90))

                Circle()
                    .trim(from: 0.15, to: 0.15 + 0.70 * progress)
                    .stroke(hud ? Color.green : accent, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(90))
                    .animation(.easeOut(duration: 0.2), value: progress)

                VStack(spacing: 2) {
                    Text(String(format: format, value))
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(hud ? .green : .primary)
                    Text(unit)
                        .font(.caption2)
                        .foregroundColor(hud ? .green.opacity(0.8) : .secondary)
                }
            }
            .frame(height: 110)

            Text(title)
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .foregroundColor(hud ? .green : .primary)
        }
        .padding(12)
        .background(hud ? Color.black : Color(UIColor.secondarySystemGroupedBackground))
        .cornerRadius(14)
    }
}

private struct ThermalBarRow: View {
    let label: String
    let tempC: Double
    let displayText: String

    var body: some View {
        let ratio = max(0, min(1, tempC / 220.0))
        let barColor: Color = tempC >= 180 ? .red : (tempC >= 110 ? .orange : .green)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.caption)
                Spacer()
                Text(displayText).font(.caption.bold()).monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.2))
                    RoundedRectangle(cornerRadius: 4)
                        .fill(barColor)
                        .frame(width: geo.size.width * ratio)
                }
            }
            .frame(height: 8)
        }
    }
}

private struct MetricPill: View {
    let title: String
    let value: String

    var body: some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundColor(.secondary)
            Text(value)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(Color(UIColor.tertiarySystemGroupedBackground))
        .cornerRadius(8)
    }
}

private struct SparklineCard: View {
    let title: String
    let values: [Double]
    var secondaryValues: [Double] = []
    let color: Color
    let unit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                if let last = values.last {
                    Text(String(format: "%.1f %@", last, unit))
                        .font(.caption.bold())
                        .monospacedDigit()
                }
            }
            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 8).fill(Color(UIColor.tertiarySystemGroupedBackground))
                    if values.count >= 2 {
                        sparkPath(values, size: geo.size)
                            .stroke(color, lineWidth: 2)
                    } else {
                        Text("Collecting samples...")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    if secondaryValues.count >= 2 {
                        sparkPath(secondaryValues, size: geo.size)
                            .stroke(Color.orange, lineWidth: 1.5)
                    }
                }
            }
            .frame(height: 70)
        }
        .padding()
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .cornerRadius(14)
    }

    private func sparkPath(_ pts: [Double], size: CGSize) -> Path {
        let minV = pts.min() ?? 0
        let maxV = pts.max() ?? 1
        let span = max(1e-3, maxV - minV)
        var path = Path()
        for (idx, val) in pts.enumerated() {
            let x = size.width * CGFloat(idx) / CGFloat(max(1, pts.count - 1))
            let y = size.height - ((CGFloat(val - minV) / CGFloat(span)) * (size.height - 10) + 5)
            if idx == 0 { path.move(to: CGPoint(x: x, y: y)) }
            else { path.addLine(to: CGPoint(x: x, y: y)) }
        }
        return path
    }
}

private struct PinPIDSheet: View {
    @EnvironmentObject var vm: OBDViewModel
    @Environment(\.dismiss) private var dismiss
    @Binding var pinnedIDs: [String]
    @State private var search = ""

    var body: some View {
        NavigationView {
            List {
                ForEach(vm.customPIDs.filter {
                    search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)
                }) { pid in
                    let isPinned = pinnedIDs.contains(pid.id)
                    Button {
                        if isPinned {
                            pinnedIDs.removeAll { $0 == pid.id }
                        } else {
                            pinnedIDs.append(pid.id)
                        }
                        DashboardLayoutStore.savePinnedIDs(pinnedIDs)
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(pid.name).font(.subheadline).foregroundColor(.primary)
                                Text("\(pid.effectiveHeader) • \(pid.command)").font(.caption2).foregroundColor(.secondary)
                            }
                            Spacer()
                            Image(systemName: isPinned ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(isPinned ? .accentColor : .secondary)
                        }
                    }
                }
            }
            .searchable(text: $search, prompt: "Search PIDs to pin")
            .navigationTitle("Customize Dashboard")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private enum DashboardLayoutStore {
    private static let key = "CarOBD.PinnedPIDs.v1"

    static func loadPinnedIDs() -> [String] {
        UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    static func savePinnedIDs(_ ids: [String]) {
        UserDefaults.standard.set(ids, forKey: key)
    }
}
