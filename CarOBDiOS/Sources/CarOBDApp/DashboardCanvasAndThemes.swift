import SwiftUI
import CarOBDCore

enum DashboardTheme: String, CaseIterable, Identifiable, Codable {
    case classicSport = "Classic Sport"
    case hyundaiN = "Hyundai N Performance"
    case neonCyberpunk = "Neon Cyberpunk"
    case analogRetro = "Analog Retro"
    case minimalDigital = "Minimal Digital"
    case greenEco = "Green Eco"

    var id: String { rawValue }

    var primaryAccent: Color {
        switch self {
        case .classicSport: return .blue
        case .hyundaiN: return Color(red: 0.45, green: 0.72, blue: 0.96)
        case .neonCyberpunk: return Color(red: 1.0, green: 0.18, blue: 0.68)
        case .analogRetro: return Color(red: 0.95, green: 0.62, blue: 0.18)
        case .minimalDigital: return .primary
        case .greenEco: return Color(red: 0.16, green: 0.80, blue: 0.48)
        }
    }

    var secondaryAccent: Color {
        switch self {
        case .classicSport: return .cyan
        case .hyundaiN: return Color(red: 0.95, green: 0.22, blue: 0.22)
        case .neonCyberpunk: return .cyan
        case .analogRetro: return Color(red: 0.85, green: 0.35, blue: 0.15)
        case .minimalDigital: return .secondary
        case .greenEco: return .mint
        }
    }

    var canvasBackground: Color {
        switch self {
        case .classicSport: return CSTheme.background
        case .hyundaiN: return Color(red: 0.06, green: 0.08, blue: 0.12)
        case .neonCyberpunk: return Color(red: 0.05, green: 0.03, blue: 0.11)
        case .analogRetro: return Color(red: 0.11, green: 0.09, blue: 0.07)
        case .minimalDigital: return Color(UIColor.systemBackground)
        case .greenEco: return Color(red: 0.05, green: 0.11, blue: 0.08)
        }
    }

    var cardBackground: Color {
        switch self {
        case .classicSport: return CSTheme.surface
        case .hyundaiN: return Color(red: 0.11, green: 0.14, blue: 0.21)
        case .neonCyberpunk: return Color(red: 0.11, green: 0.07, blue: 0.20)
        case .analogRetro: return Color(red: 0.18, green: 0.15, blue: 0.11)
        case .minimalDigital: return Color(UIColor.secondarySystemBackground)
        case .greenEco: return Color(red: 0.09, green: 0.18, blue: 0.13)
        }
    }

    func isDarkCanvas(isLight: Bool) -> Bool {
        switch self {
        case .classicSport: return !isLight
        case .hyundaiN, .neonCyberpunk, .analogRetro, .greenEco: return true
        case .minimalDigital: return false
        }
    }
}

enum WidgetStyle: String, CaseIterable, Codable, Identifiable {
    case circularGauge = "Circular Dial"
    case digitalCard = "Digital Readout"
    case horizontalBar = "Bar Gauge"
    case sparkline = "Mini Sparkline"

    var id: String { rawValue }
}

enum WidgetSize: String, CaseIterable, Codable, Identifiable {
    case small = "Small"
    case medium = "Medium"
    case large = "Large"

    var id: String { rawValue }

    var dimensions: CGSize {
        switch self {
        case .small: return CGSize(width: 148, height: 112)
        case .medium: return CGSize(width: 172, height: 152)
        case .large: return CGSize(width: 344, height: 140)
        }
    }
}

struct DashboardCanvasWidget: Codable, Identifiable, Equatable {
    var id: String
    var pidKey: String
    var isStandardPID: Bool
    var title: String
    var unitCode: Int?
    var style: WidgetStyle
    var size: WidgetSize
    var x: Double
    var y: Double
    var minValue: Double
    var maxValue: Double
}

enum DashboardCanvasStore {
    private static let widgetsKey = "CarOBD.CanvasWidgets.v1"
    private static let themeKey = "CarOBD.DashboardTheme.v1"

    static func loadTheme() -> DashboardTheme {
        guard let raw = UserDefaults.standard.string(forKey: themeKey),
              let theme = DashboardTheme(rawValue: raw) else {
            return .classicSport
        }
        return theme
    }

    static func saveTheme(_ theme: DashboardTheme) {
        UserDefaults.standard.set(theme.rawValue, forKey: themeKey)
    }

    static func loadWidgets() -> [DashboardCanvasWidget] {
        guard let data = UserDefaults.standard.data(forKey: widgetsKey),
              let decoded = try? JSONDecoder().decode([DashboardCanvasWidget].self, from: data),
              !decoded.isEmpty else {
            return defaultWidgets()
        }
        return decoded
    }

    static func saveWidgets(_ widgets: [DashboardCanvasWidget]) {
        if let data = try? JSONEncoder().encode(widgets) {
            UserDefaults.standard.set(data, forKey: widgetsKey)
        }
    }

    static func defaultWidgets() -> [DashboardCanvasWidget] {
        [
            DashboardCanvasWidget(id: "w_rpm", pidKey: "0C", isStandardPID: true, title: "Engine RPM", unitCode: nil, style: .circularGauge, size: .medium, x: 96, y: 86, minValue: 0, maxValue: 7000),
            DashboardCanvasWidget(id: "w_spd", pidKey: "0D", isStandardPID: true, title: "Vehicle Speed", unitCode: 1, style: .circularGauge, size: .medium, x: 276, y: 86, minValue: 0, maxValue: 220),
            DashboardCanvasWidget(id: "w_ect", pidKey: "05", isStandardPID: true, title: "Coolant Temp", unitCode: 15, style: .horizontalBar, size: .small, x: 96, y: 230, minValue: 0, maxValue: 130),
            DashboardCanvasWidget(id: "w_tps", pidKey: "49", isStandardPID: true, title: "Throttle", unitCode: nil, style: .digitalCard, size: .small, x: 276, y: 230, minValue: 0, maxValue: 100),
        ]
    }

    static func importDashboardLayout(from data: Data) throws -> (widgets: [DashboardCanvasWidget], result: ImportedDashboardResult) {
        let pages = try DashboardLayoutImporter.decodePages(from: data)
        var imported: [DashboardCanvasWidget] = []
        var titles: [String] = []
        for (pageIdx, page) in pages.enumerated() {
            let pageTitle = page.Title ?? "Page \(pageIdx + 1)"
            titles.append(pageTitle)
            for (itemIdx, item) in page.Items.enumerated() {
                let pidId = item.PID_Id ?? 0
                let mapped = DashboardLayoutImporter.mapPIDId(pidId)
                let style: WidgetStyle
                switch item.ItemType ?? 0 {
                case 2, 5, 6: style = .circularGauge
                case 1: style = .horizontalBar
                default: style = .digitalCard
                }
                let col = itemIdx % 2
                let row = imported.count / 2
                let x = 96.0 + Double(col) * 180.0
                let y = 86.0 + Double(row) * 144.0
                let title = (item.CustomName?.isEmpty == false) ? item.CustomName! : mapped.defaultTitle
                let widget = DashboardCanvasWidget(
                    id: "cs_\(pageIdx)_\(itemIdx)_\(pidId)",
                    pidKey: mapped.key,
                    isStandardPID: mapped.isStandard,
                    title: title,
                    unitCode: nil,
                    style: style,
                    size: style == .circularGauge ? .medium : .small,
                    x: x,
                    y: y,
                    minValue: item.Minimum ?? 0,
                    maxValue: item.Maximum ?? 100
                )
                imported.append(widget)
            }
        }
        return (imported, ImportedDashboardResult(pagesCount: pages.count, widgetsCount: imported.count, pageTitles: titles))
    }
}

struct FreeformDashboardCanvas: View {
    @Environment(\.carobdThemeStamp) private var themeStamp
    @EnvironmentObject var vm: OBDViewModel
    @Binding var widgets: [DashboardCanvasWidget]
    @Binding var theme: DashboardTheme
    @State private var isEditing = false
    @State private var selectedWidget: DashboardCanvasWidget?
    @State private var showAddWidget = false
    @State private var dragOffsets: [String: CGSize] = [:]

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Menu {
                    ForEach(DashboardTheme.allCases) { t in
                        Button {
                            theme = t
                            DashboardCanvasStore.saveTheme(t)
                        } label: {
                            HStack {
                                Text(t.rawValue)
                                if t == theme { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    Label("Theme", systemImage: "paintpalette")
                        .font(CSTheme.textFont(size: 12, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.secondary.opacity(0.15))
                        .cornerRadius(8)
                }

                Spacer()

                if isEditing {
                    Menu {
                        Button("1 Big + 2 Small") {
                            widgets = [
                                DashboardCanvasWidget(id: "t_rpm", pidKey: "0C", isStandardPID: true, title: "Engine RPM", unitCode: nil, style: .circularGauge, size: .large, x: 186, y: 92, minValue: 0, maxValue: 7000),
                                DashboardCanvasWidget(id: "t_spd", pidKey: "0D", isStandardPID: true, title: "Vehicle Speed", unitCode: 1, style: .circularGauge, size: .medium, x: 96, y: 248, minValue: 0, maxValue: 220),
                                DashboardCanvasWidget(id: "t_ect", pidKey: "05", isStandardPID: true, title: "Coolant Temp", unitCode: 15, style: .circularGauge, size: .medium, x: 276, y: 248, minValue: 0, maxValue: 130)
                            ]
                            DashboardCanvasStore.saveWidgets(widgets)
                        }
                        Button("4x2 Digital Table") {
                            widgets = [
                                DashboardCanvasWidget(id: "t_rpm", pidKey: "0C", isStandardPID: true, title: "RPM", unitCode: nil, style: .digitalCard, size: .small, x: 96, y: 76, minValue: 0, maxValue: 7000),
                                DashboardCanvasWidget(id: "t_spd", pidKey: "0D", isStandardPID: true, title: "Speed", unitCode: 1, style: .digitalCard, size: .small, x: 276, y: 76, minValue: 0, maxValue: 220),
                                DashboardCanvasWidget(id: "t_ect", pidKey: "05", isStandardPID: true, title: "Coolant", unitCode: 15, style: .horizontalBar, size: .small, x: 96, y: 204, minValue: 0, maxValue: 130),
                                DashboardCanvasWidget(id: "t_tps", pidKey: "49", isStandardPID: true, title: "Throttle", unitCode: nil, style: .horizontalBar, size: .small, x: 276, y: 204, minValue: 0, maxValue: 100),
                                DashboardCanvasWidget(id: "t_bst", pidKey: "CALC_237", isStandardPID: false, title: "Boost", unitCode: nil, style: .digitalCard, size: .small, x: 96, y: 332, minValue: -15, maxValue: 26),
                                DashboardCanvasWidget(id: "t_iat", pidKey: "0F", isStandardPID: true, title: "Intake Air", unitCode: 15, style: .digitalCard, size: .small, x: 276, y: 332, minValue: -10, maxValue: 90)
                            ]
                            DashboardCanvasStore.saveWidgets(widgets)
                        }
                        Button("Reset Default") {
                            widgets = DashboardCanvasStore.defaultWidgets()
                            DashboardCanvasStore.saveWidgets(widgets)
                        }
                    } label: {
                        Label("Template", systemImage: "square.grid.2x2")
                            .font(CSTheme.textFont(size: 12, weight: .semibold))
                    }
                    Button {
                        showAddWidget = true
                    } label: {
                        Label("Add", systemImage: "plus.circle.fill")
                            .font(CSTheme.textFont(size: 12, weight: .semibold))
                    }
                }

                Button(isEditing ? "Done" : "Edit Layout") {
                    isEditing.toggle()
                }
                .font(CSTheme.textFont(size: 12, weight: .bold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(isEditing ? Color.accentColor : Color.secondary.opacity(0.15))
                .foregroundColor(isEditing ? .white : .primary)
                .cornerRadius(8)
            }

            if isEditing {
                Text("Drag widgets to reposition. Tap any widget to resize, restyle, or remove.")
                    .font(CSTheme.textFont(size: 11, weight: .regular))
                    .foregroundColor(.secondary)
            }

            GeometryReader { canvasGeo in
                let maxX = max(360.0, Double(canvasGeo.size.width) - 80.0)
                let maxY = max(360.0, Double(canvasGeo.size.height) - 60.0)
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(theme.canvasBackground)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .stroke(isEditing ? theme.primaryAccent.opacity(0.5) : Color.secondary.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: isEditing ? [6, 4] : []))
                        )

                    ForEach(widgets) { widget in
                        let offset = dragOffsets[widget.id] ?? .zero
                        canvasCard(for: widget)
                            .frame(width: widget.size.dimensions.width, height: widget.size.dimensions.height)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(isEditing ? theme.primaryAccent : Color.clear, lineWidth: 1.5)
                            )
                            .position(
                                x: max(80, widget.x + offset.width),
                                y: max(60, widget.y + offset.height)
                            )
                            .gesture(
                                DragGesture()
                                    .onChanged { value in
                                        guard isEditing else { return }
                                        dragOffsets[widget.id] = value.translation
                                    }
                                    .onEnded { value in
                                        guard isEditing else { return }
                                        if let idx = widgets.firstIndex(where: { $0.id == widget.id }) {
                                            let snappedX = ((widgets[idx].x + value.translation.width) / 8.0).rounded() * 8.0
                                            let snappedY = ((widgets[idx].y + value.translation.height) / 8.0).rounded() * 8.0
                                            widgets[idx].x = max(80, min(maxX, snappedX))
                                            widgets[idx].y = max(60, min(maxY, snappedY))
                                            DashboardCanvasStore.saveWidgets(widgets)
                                        }
                                        dragOffsets[widget.id] = nil
                                    }
                            )
                            .onTapGesture {
                                if isEditing {
                                    selectedWidget = widget
                                }
                            }
                    }
                }
            }
            .frame(minHeight: 540)
        }
        .sheet(item: $selectedWidget) { widget in
            WidgetInspectorSheet(widget: widget) { updated in
                if let idx = widgets.firstIndex(where: { $0.id == updated.id }) {
                    widgets[idx] = updated
                    DashboardCanvasStore.saveWidgets(widgets)
                }
            } onDelete: {
                widgets.removeAll { $0.id == widget.id }
                DashboardCanvasStore.saveWidgets(widgets)
            }
        }
        .sheet(isPresented: $showAddWidget) {
            AddCanvasWidgetSheet { newWidget in
                widgets.append(newWidget)
                DashboardCanvasStore.saveWidgets(widgets)
            }
        }
    }

    private func rawValue(for widget: DashboardCanvasWidget) -> Double {
        if widget.pidKey.hasPrefix("CALC_"),
           let pidId = Int(widget.pidKey.replacingOccurrences(of: "CALC_", with: "")) {
            return vm.calculatedSnapshot.valuesByPIDId[pidId] ?? 0
        }
        if widget.isStandardPID, let pidByte = UInt8(widget.pidKey, radix: 16) {
            return vm.uiLiveValues[pidByte] ?? 0
        }
        return vm.uiCustomValues[widget.pidKey] ?? 0
    }

    private func formatted(for widget: DashboardCanvasWidget) -> (value: Double, unit: String, text: String) {
        let raw = rawValue(for: widget)
        if widget.pidKey.hasPrefix("CALC_"),
           let pidId = Int(widget.pidKey.replacingOccurrences(of: "CALC_", with: "")) {
            let mapped = DashboardLayoutImporter.mapPIDId(pidId)
            return (raw, mapped.unit, String(format: "%.1f %@", raw, mapped.unit).trimmingCharacters(in: .whitespaces))
        }
        if let code = widget.unitCode {
            let r = vm.formattedValue(raw, unitCode: code)
            return (r.value, r.unit, r.text)
        }
        if widget.isStandardPID, let pidByte = UInt8(widget.pidKey, radix: 16),
           let std = PIDRegistry.standardPIDs.first(where: { $0.id == pidByte }) {
            return (raw, std.unit, String(format: "%.1f %@", raw, std.unit))
        }
        let unit = vm.customPIDs.first(where: { $0.id == widget.pidKey })?.unitLabel ?? ""
        return (raw, unit, String(format: "%.1f %@", raw, unit).trimmingCharacters(in: .whitespaces))
    }

    @ViewBuilder
    private func canvasCard(for widget: DashboardCanvasWidget) -> some View {
        let f = formatted(for: widget)
        let span = max(1e-3, widget.maxValue - widget.minValue)
        let progress = min(1.0, max(0.0, (f.value - widget.minValue) / span))
        let darkCanvas = theme.isDarkCanvas(isLight: themeStamp >= 100)
        let foreground: Color = darkCanvas ? .white : .primary

        VStack(spacing: 6) {
            Text(widget.title)
                .font(CSTheme.textFont(size: 12, weight: .semibold))
                .foregroundColor(darkCanvas ? .white.opacity(0.8) : .secondary)
                .lineLimit(1)

            switch widget.style {
            case .circularGauge:
                ZStack {
                    Circle()
                        .trim(from: 0.15, to: 0.85)
                        .stroke(theme.primaryAccent.opacity(0.22), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                        .rotationEffect(.degrees(90))
                    Circle()
                        .trim(from: 0.15, to: 0.15 + 0.70 * progress)
                        .stroke(
                            LinearGradient(colors: [theme.primaryAccent, theme.secondaryAccent], startPoint: .leading, endPoint: .trailing),
                            style: StrokeStyle(lineWidth: 9, lineCap: .round)
                        )
                        .rotationEffect(.degrees(90))
                    VStack(spacing: 1) {
                        Text(String(format: "%.0f", f.value))
                            .font(CSTheme.headFont(size: 20, weight: .bold))
                            .monospacedDigit()
                            .foregroundColor(foreground)
                        Text(f.unit)
                            .font(CSTheme.textFont(size: 11, weight: .regular))
                            .foregroundColor(darkCanvas ? .white.opacity(0.7) : .secondary)
                    }
                }
                .frame(height: 88)

            case .digitalCard:
                Spacer(minLength: 2)
                Text(String(format: "%.1f", f.value))
                    .font(CSTheme.headFont(size: 26, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(theme.primaryAccent)
                Text(f.unit)
                    .font(CSTheme.textFont(size: 11, weight: .regular))
                    .foregroundColor(darkCanvas ? .white.opacity(0.7) : .secondary)
                Text(String(format: "%.0f – %.0f", widget.minValue, widget.maxValue))
                    .font(CSTheme.textFont(size: 9.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundColor(darkCanvas ? .white.opacity(0.5) : .secondary)
                Spacer(minLength: 2)

            case .horizontalBar:
                Spacer(minLength: 2)
                Text(f.text)
                    .font(CSTheme.textFont(size: 15, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(foreground)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(theme.primaryAccent.opacity(0.2))
                        Capsule()
                            .fill(LinearGradient(colors: [theme.primaryAccent, theme.secondaryAccent], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(6, geo.size.width * progress))
                    }
                }
                .frame(height: 10)
                Spacer(minLength: 2)

            case .sparkline:
                let histKey = widget.isStandardPID ? "STD_\(widget.pidKey.uppercased())" : "CUST_\(widget.pidKey)"
                let pts = vm.uiSensorHistories[histKey] ?? []
                Text(f.text)
                    .font(CSTheme.textFont(size: 15, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(theme.primaryAccent)
                GeometryReader { geo in
                    if pts.count >= 2 {
                        Path { path in
                            for (i, v) in pts.enumerated() {
                                let x = geo.size.width * CGFloat(i) / CGFloat(max(1, pts.count - 1))
                                let norm = min(1.0, max(0.0, (v - widget.minValue) / span))
                                let y = geo.size.height * (1.0 - CGFloat(norm))
                                if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                                else { path.addLine(to: CGPoint(x: x, y: y)) }
                            }
                        }
                        .stroke(theme.primaryAccent, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    } else {
                        Capsule()
                            .fill(theme.secondaryAccent.opacity(0.35))
                            .frame(width: max(8, geo.size.width * progress), height: 6)
                    }
                }
                .frame(height: 28)
                Spacer(minLength: 2)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.cardBackground)
        .cornerRadius(14)
    }
}

private struct WidgetInspectorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var widget: DashboardCanvasWidget
    let onSave: (DashboardCanvasWidget) -> Void
    let onDelete: () -> Void

    var body: some View {
        NavigationView {
            Form {
                Section("Appearance") {
                    TextField("Title", text: $widget.title)
                    Picker("Style", selection: $widget.style) {
                        ForEach(WidgetStyle.allCases) { s in
                            Text(s.rawValue).tag(s)
                        }
                    }
                    Picker("Size", selection: $widget.size) {
                        ForEach(WidgetSize.allCases) { sz in
                            Text(sz.rawValue).tag(sz)
                        }
                    }
                }
                Section("Gauge Range") {
                    HStack {
                        Text("Min")
                        Spacer()
                        TextField("Min", value: $widget.minValue, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("Max")
                        Spacer()
                        TextField("Max", value: $widget.maxValue, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                    }
                }
                Section {
                    Button("Delete Widget", role: .destructive) {
                        onDelete()
                        dismiss()
                    }
                }
            }
            .navigationTitle("Edit Widget")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(widget)
                        dismiss()
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

private struct AddCanvasWidgetSheet: View {
    @EnvironmentObject var vm: OBDViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    let onAdd: (DashboardCanvasWidget) -> Void

    var body: some View {
        NavigationView {
            List {
                Section("Standard OBD-II PIDs") {
                    ForEach(PIDRegistry.standardPIDs.filter {
                        search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)
                    }) { pid in
                        Button {
                            onAdd(DashboardCanvasWidget(
                                id: UUID().uuidString,
                                pidKey: String(format: "%02X", pid.id),
                                isStandardPID: true,
                                title: pid.name,
                                unitCode: nil,
                                style: .circularGauge,
                                size: .small,
                                x: 180,
                                y: 200,
                                minValue: 0,
                                maxValue: pid.id == 0x0C ? 7000 : 220
                            ))
                            dismiss()
                        } label: {
                            HStack {
                                Text(pid.name).foregroundColor(.primary)
                                Spacer()
                                Text(pid.unit).font(CSTheme.textFont(size: 12, weight: .regular)).foregroundColor(.secondary)
                            }
                        }
                    }
                }

                Section("Custom / Vehicle PIDs") {
                    ForEach(vm.customPIDs.filter {
                        search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)
                    }) { pid in
                        Button {
                            onAdd(DashboardCanvasWidget(
                                id: UUID().uuidString,
                                pidKey: pid.id,
                                isStandardPID: false,
                                title: pid.name,
                                unitCode: pid.units,
                                style: .digitalCard,
                                size: .small,
                                x: 180,
                                y: 260,
                                minValue: 0,
                                maxValue: 200
                            ))
                            dismiss()
                        } label: {
                            HStack {
                                Text(pid.name).foregroundColor(.primary)
                                Spacer()
                                Text(pid.unitLabel).font(CSTheme.textFont(size: 12, weight: .regular)).foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
            .searchable(text: $search, prompt: "Search PIDs")
            .navigationTitle("Add Canvas Widget")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}
