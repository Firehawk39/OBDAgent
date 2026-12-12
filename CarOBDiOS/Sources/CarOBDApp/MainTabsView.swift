import SwiftUI
import CoreLocation
import CarOBDCore

// MARK: - 1. Trips Tab (with Image 2 Trip Detail & OBD Data Chart)

struct TripsTabView: View {
    @EnvironmentObject var vm: OBDViewModel
    @State private var selectedTrip: TripRecord?

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    // Active Trip & Data Recording Header Card
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(vm.activeTrip.isActive ? "Active Drive Recording" : "Point A → Point B Trips")
                                    .font(CSTheme.textFont(size: 15, weight: .bold))
                                    .foregroundColor(CSTheme.textPrimary)
                                Text(vm.activeTrip.isActive
                                     ? String(format: "%.2f km • %d stops • %.0f km/h max", vm.activeTrip.distanceKm, vm.activeTrip.stopsCount, vm.activeTrip.maxSpeedKmh)
                                     : "Auto-records GPS routes & OBD telemetry when polling starts.")
                                    .font(CSTheme.textFont(size: 12, weight: .regular))
                                    .foregroundColor(vm.activeTrip.isActive ? CSTheme.connectGreen : CSTheme.textSecondary)
                            }
                            Spacer()
                            Button(vm.activeTrip.isActive ? "End & Save" : "Start") {
                                if vm.activeTrip.isActive {
                                    vm.finishAndSaveTrip()
                                } else {
                                    vm.startTrip()
                                }
                            }
                            .font(CSTheme.textFont(size: 12, weight: .bold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(vm.activeTrip.isActive ? CSTheme.amber : CSTheme.connectGreen)
                            .cornerRadius(8)
                        }

                        NavigationLink(destination: DataRecordingView()) {
                            HStack {
                                Image(systemName: "waveform.path.ecg")
                                    .foregroundColor(CSTheme.amber)
                                Text("Data Recording & CSV Replay (\(vm.importedLogs.count) logs)")
                                    .font(CSTheme.textFont(size: 13, weight: .semibold))
                                    .foregroundColor(CSTheme.textPrimary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(CSTheme.textFont(size: 11, weight: .regular))
                                    .foregroundColor(CSTheme.textSecondary)
                            }
                            .padding(10)
                            .background(CSTheme.surfaceElevated)
                            .cornerRadius(10)
                        }
                    }
                    .padding(12)
                    .csCard()

                    if vm.savedTrips.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "map.fill")
                                .font(CSTheme.textFont(size: 34, weight: .regular))
                                .foregroundColor(CSTheme.textSecondary)
                            Text("No saved trips yet. Start live polling or tap Start above to log your first drive.")
                                .font(CSTheme.textFont(size: 13, weight: .regular))
                                .foregroundColor(CSTheme.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(28)
                        .frame(maxWidth: .infinity)
                        .csCard()
                    } else {
                        ForEach(vm.savedTrips) { trip in
                            Button {
                                selectedTrip = trip
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text("\(trip.startPlace) → \(trip.endPlace)")
                                            .font(CSTheme.textFont(size: 15, weight: .semibold))
                                            .foregroundColor(CSTheme.textPrimary)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(String(format: "%.1f km", trip.distanceKm))
                                            .font(CSTheme.headFont(size: 14, weight: .bold))
                                            .monospacedDigit()
                                            .foregroundColor(CSTheme.amber)
                                    }

                                    HStack(spacing: 12) {
                                        Label(String(format: "%.1f km/L", trip.avgKmPerLiter), systemImage: "fuelpump")
                                        Label(String(format: "%.0f rpm max", trip.maxRPM), systemImage: "gauge")
                                        Label("\(trip.stopsCount) stops", systemImage: "pause.circle")
                                    }
                                    .font(CSTheme.textFont(size: 11.5, weight: .regular))
                                    .foregroundColor(CSTheme.textSecondary)
                                }
                                .padding(12)
                                .csCard()
                            }
                        }
                    }
                }
                .padding(12)
            }
        }
        .navigationTitle("Trips")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedTrip) { trip in
            TripDetailView(trip: trip)
        }
    }
}

struct TripDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let trip: TripRecord
    @State private var selectedChannel = 1 // 0=Speed, 1=RPM, 2=Throttle, 3=Coolant

    private let channels = ["Speed", "RPM", "Throttle", "Coolant"]

    var body: some View {
        NavigationView {
            ZStack {
                CSTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 12) {
                        if !trip.routePoints.isEmpty {
                            RouteMapView(
                                coordinates: trip.routePoints.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) },
                                startTitle: "Point A: \(trip.startPlace)",
                                endTitle: "Point B: \(trip.endPlace)"
                            )
                            .frame(height: 190)
                            .cornerRadius(14)
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(CSTheme.border, lineWidth: 1))
                        }

                        // Image 2 Top 3-Column Header Strip
                        HStack(spacing: 0) {
                            tripHeaderMetric(icon: "point.topleft.down.curvedto.point.bottomright.up", value: "\(trip.routePoints.count)", label: "Waypoints")
                            Divider().frame(height: 30).background(CSTheme.border)
                            tripHeaderMetric(icon: "scope", value: "± 5 m", label: "Precision")
                            Divider().frame(height: 30).background(CSTheme.border)
                            tripHeaderMetric(icon: "location.fill", value: "Auto", label: "Detection")
                        }
                        .padding(.vertical, 10)
                        .csCard()

                        // Image 2 Consumption Card
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label("Consumption", systemImage: "fuelpump.fill")
                                    .font(CSTheme.textFont(size: 14, weight: .bold))
                                    .foregroundColor(CSTheme.textPrimary)
                                Spacer()
                                Text("On-Board Reading")
                                    .font(CSTheme.textFont(size: 10.5, weight: .semibold))
                                    .foregroundColor(CSTheme.amber)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(CSTheme.amberSoft)
                                    .cornerRadius(8)
                            }

                            HStack(spacing: 6) {
                                Text("Fuel Efficiency")
                                    .font(CSTheme.textFont(size: 12, weight: .regular))
                                    .foregroundColor(CSTheme.textSecondary)
                                Text("On-Board")
                                    .font(CSTheme.textFont(size: 10, weight: .semibold))
                                    .foregroundColor(CSTheme.amber)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(CSTheme.amberSoft)
                                    .cornerRadius(5)
                            }

                            Text(String(format: "%.1f km/L", trip.avgKmPerLiter))
                                .font(CSTheme.headFont(size: 30, weight: .bold))
                                .monospacedDigit()
                                .foregroundColor(CSTheme.textPrimary)

                            HStack(spacing: 28) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(String(format: "%.2f L", trip.fuelUsedLiters))
                                        .font(CSTheme.textFont(size: 14, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundColor(CSTheme.textPrimary)
                                    Text("Fuel Used")
                                        .font(CSTheme.textFont(size: 11, weight: .regular))
                                        .foregroundColor(CSTheme.textSecondary)
                                }
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(String(format: "₹%.0f", trip.fuelCost))
                                        .font(CSTheme.textFont(size: 14, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundColor(CSTheme.textPrimary)
                                    Text("Cost")
                                        .font(CSTheme.textFont(size: 11, weight: .regular))
                                        .foregroundColor(CSTheme.textSecondary)
                                }
                            }
                        }
                        .padding(14)
                        .csCard()

                        // Image 2 OBD Data Interactive Multi-Channel Card
                        obdDataCard
                    }
                    .padding(12)
                }
            }
            .navigationTitle("Trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func tripHeaderMetric(icon: String, value: String, label: String) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(CSTheme.textFont(size: 11, weight: .regular))
                    .foregroundColor(CSTheme.textSecondary)
                Text(value)
                    .font(CSTheme.headFont(size: 13, weight: .bold))
                    .foregroundColor(CSTheme.textPrimary)
            }
            Text(label)
                .font(CSTheme.textFont(size: 10.5, weight: .regular))
                .foregroundColor(CSTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var obdDataCard: some View {
        let vals = seriesValues(for: selectedChannel)
        let speedVals = trip.telemetryPoints.map(\.speedKmh)
        let unit = channelUnit(for: selectedChannel)
        let minV = vals.min() ?? 0
        let avgV = vals.isEmpty ? 0 : vals.reduce(0, +) / Double(vals.count)
        let maxV = vals.max() ?? fallbackPeak(for: selectedChannel)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("OBD Data", systemImage: "waveform.path.ecg")
                    .font(CSTheme.textFont(size: 14, weight: .bold))
                    .foregroundColor(CSTheme.textPrimary)
                Spacer()
                Text(trip.telemetryPoints.isEmpty ? "Summary" : "Time Series")
                    .font(CSTheme.textFont(size: 10.5, weight: .bold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(CSTheme.amber)
                    .cornerRadius(8)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(0..<channels.count, id: \.self) { idx in
                        let active = selectedChannel == idx
                        Button {
                            selectedChannel = idx
                        } label: {
                            Text(channels[idx])
                                .font(CSTheme.textFont(size: 12, weight: .semibold))
                                .foregroundColor(active ? .black : CSTheme.textSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(active ? (idx == 0 ? CSTheme.cyanAccent : CSTheme.amber) : CSTheme.surfaceElevated)
                                .cornerRadius(14)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("\(channels[selectedChannel]) Peak")
                    .font(CSTheme.textFont(size: 11.5, weight: .regular))
                    .foregroundColor(CSTheme.textSecondary)
                Text(String(format: "%.0f %@", maxV, unit))
                    .font(CSTheme.headFont(size: 26, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(CSTheme.textPrimary)
            }

            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(CSTheme.background.opacity(0.6))
                    if vals.count >= 2 {
                        filledLineChart(vals, size: geo.size, color: selectedChannel == 0 ? CSTheme.cyanAccent : CSTheme.amber)
                        if selectedChannel == 1 && speedVals.count >= 2 {
                            lineOnlyChart(speedVals, size: geo.size, color: CSTheme.cyanAccent)
                        }
                    } else {
                        Text("Detailed time-series will appear on newly recorded drives.")
                            .font(CSTheme.textFont(size: 11, weight: .regular))
                            .foregroundColor(CSTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding()
                    }
                }
            }
            .frame(height: 135)

            HStack {
                VStack(alignment: .leading) {
                    Text(String(format: "%.0f %@", minV, unit))
                        .font(CSTheme.headFont(size: 13, weight: .bold))
                        .foregroundColor(CSTheme.textPrimary)
                    Text("Minimum")
                        .font(CSTheme.textFont(size: 10.5, weight: .regular))
                        .foregroundColor(CSTheme.textSecondary)
                }
                Spacer()
                VStack(alignment: .center) {
                    Text(String(format: "%.0f %@", avgV, unit))
                        .font(CSTheme.headFont(size: 13, weight: .bold))
                        .foregroundColor(CSTheme.textPrimary)
                    Text("Average")
                        .font(CSTheme.textFont(size: 10.5, weight: .regular))
                        .foregroundColor(CSTheme.textSecondary)
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Text(String(format: "%.0f %@", maxV, unit))
                        .font(CSTheme.headFont(size: 13, weight: .bold))
                        .foregroundColor(CSTheme.textPrimary)
                    Text("Maximum")
                        .font(CSTheme.textFont(size: 10.5, weight: .regular))
                        .foregroundColor(CSTheme.textSecondary)
                }
            }
        }
        .padding(14)
        .csCard()
    }

    private func seriesValues(for idx: Int) -> [Double] {
        switch idx {
        case 0: return trip.telemetryPoints.map(\.speedKmh)
        case 1: return trip.telemetryPoints.map(\.rpm)
        case 2: return trip.telemetryPoints.map(\.throttlePct)
        default: return trip.telemetryPoints.map(\.coolantC)
        }
    }

    private func channelUnit(for idx: Int) -> String {
        switch idx {
        case 0: return "km/h"
        case 1: return "rpm"
        case 2: return "%"
        default: return "°C"
        }
    }

    private func fallbackPeak(for idx: Int) -> Double {
        switch idx {
        case 0: return trip.maxSpeedKmh
        case 1: return trip.maxRPM
        case 2: return 100
        default: return trip.maxCoolantC
        }
    }

    @ViewBuilder
    private func filledLineChart(_ pts: [Double], size: CGSize, color: Color) -> some View {
        let minV = pts.min() ?? 0
        let maxV = pts.max() ?? 1
        let span = max(1e-3, maxV - minV)
        ZStack {
            Path { p in
                p.move(to: CGPoint(x: 0, y: size.height))
                for (i, v) in pts.enumerated() {
                    let x = size.width * CGFloat(i) / CGFloat(max(1, pts.count - 1))
                    let y = size.height - ((CGFloat(v - minV) / CGFloat(span)) * (size.height - 16) + 8)
                    p.addLine(to: CGPoint(x: x, y: y))
                }
                p.addLine(to: CGPoint(x: size.width, y: size.height))
                p.closeSubpath()
            }
            .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0.03)], startPoint: .top, endPoint: .bottom))

            Path { p in
                for (i, v) in pts.enumerated() {
                    let x = size.width * CGFloat(i) / CGFloat(max(1, pts.count - 1))
                    let y = size.height - ((CGFloat(v - minV) / CGFloat(span)) * (size.height - 16) + 8)
                    if i == 0 { p.move(to: CGPoint(x: x, y: y)) }
                    else { p.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(color, lineWidth: 2)
        }
    }

    private func lineOnlyChart(_ pts: [Double], size: CGSize, color: Color) -> Path {
        let minV = pts.min() ?? 0
        let maxV = pts.max() ?? 1
        let span = max(1e-3, maxV - minV)
        var p = Path()
        for (i, v) in pts.enumerated() {
            let x = size.width * CGFloat(i) / CGFloat(max(1, pts.count - 1))
            let y = size.height - ((CGFloat(v - minV) / CGFloat(span)) * (size.height - 16) + 8)
            if i == 0 { p.move(to: CGPoint(x: x, y: y)) }
            else { p.addLine(to: CGPoint(x: x, y: y)) }
        }
        return p
    }
}

// MARK: - 2. Fuel Tab

struct FuelTabView: View {
    @EnvironmentObject var vm: OBDViewModel
    @State private var showAddSheet = false

    var body: some View {
        let stats = FuelLogStore.computeStats(for: vm.fuelLogs)
        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        CSDigitalTile(title: "PUMP ECONOMY", value: String(format: "%.1f", stats.avgKmPerLiter), unit: "km/L", accent: CSTheme.amber)
                        CSDigitalTile(title: "COST PER KM", value: String(format: "₹%.2f", stats.costPerKm), unit: "/km", accent: CSTheme.connectGreen)
                        CSDigitalTile(title: "TOTAL FUEL", value: String(format: "%.1f", stats.totalLiters), unit: "L", accent: CSTheme.cyanAccent)
                        CSDigitalTile(title: "TOTAL SPEND", value: String(format: "₹%.0f", stats.totalCost), unit: "", accent: CSTheme.textPrimary)
                    }

                    if vm.fuelLogs.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "fuelpump.fill")
                                .font(CSTheme.textFont(size: 32, weight: .regular))
                                .foregroundColor(CSTheme.amber)
                            Text("Log your tank fill-ups to track real pump km/L and running cost alongside OBD estimates.")
                                .font(CSTheme.textFont(size: 13, weight: .regular))
                                .foregroundColor(CSTheme.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(24)
                        .frame(maxWidth: .infinity)
                        .csCard()
                    } else {
                        ForEach(vm.fuelLogs) { entry in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(String(format: "%.2f L", entry.liters))
                                            .font(CSTheme.textFont(size: 15, weight: .bold))
                                            .foregroundColor(CSTheme.textPrimary)
                                        if entry.isFullTank {
                                            Text("FULL")
                                                .font(CSTheme.textFont(size: 9, weight: .bold))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 2)
                                                .background(CSTheme.amberSoft)
                                                .foregroundColor(CSTheme.amber)
                                                .cornerRadius(4)
                                        }
                                    }
                                    Text(String(format: "%.0f km • ₹%.2f/L", entry.odometerKm, entry.pricePerLiter))
                                        .font(CSTheme.textFont(size: 12, weight: .regular))
                                        .foregroundColor(CSTheme.textSecondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text(String(format: "₹%.0f", entry.totalCost))
                                        .font(CSTheme.headFont(size: 15, weight: .bold))
                                        .foregroundColor(CSTheme.amber)
                                    Text(entry.date, style: .date)
                                        .font(CSTheme.textFont(size: 10.5, weight: .regular))
                                        .foregroundColor(CSTheme.textSecondary)
                                }
                            }
                            .padding(12)
                            .csCard()
                            .contextMenu {
                                Button("Delete", role: .destructive) {
                                    vm.deleteFuelLog(id: entry.id)
                                }
                            }
                        }
                    }
                }
                .padding(12)
            }
        }
        .navigationTitle("Fuel")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showAddSheet = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .foregroundColor(CSTheme.amber)
                }
            }
        }
        .sheet(isPresented: $showAddSheet) {
            AddFuelSheet()
        }
    }
}

private struct AddFuelSheet: View {
    @EnvironmentObject var vm: OBDViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var odometerText = ""
    @State private var litersText = ""
    @State private var priceText = "100.0"
    @State private var isFull = true
    @State private var note = ""

    var body: some View {
        NavigationView {
            ZStack {
                CSTheme.background.ignoresSafeArea()
                VStack(spacing: 12) {
                    fieldRow("Odometer (km)", text: $odometerText, keyboard: .decimalPad)
                    fieldRow("Fuel Volume (Liters)", text: $litersText, keyboard: .decimalPad)
                    fieldRow("Price per Liter (₹)", text: $priceText, keyboard: .decimalPad)
                    Toggle("Full Tank Fill-Up", isOn: $isFull)
                        .foregroundColor(CSTheme.textPrimary)
                        .padding(12)
                        .csCard()
                    fieldRow("Station / Note", text: $note, keyboard: .default)
                    Spacer()
                    Button("Save Fill-Up") {
                        let odo = Double(odometerText) ?? vm.effectiveOdometerKm
                        let lit = Double(litersText) ?? 0
                        let pr = Double(priceText) ?? 100
                        if lit > 0 {
                            vm.addFuelLog(FuelFillUpRecord(
                                odometerKm: odo,
                                liters: lit,
                                pricePerLiter: pr,
                                isFullTank: isFull,
                                stationNote: note
                            ))
                            dismiss()
                        }
                    }
                    .font(CSTheme.textFont(size: 16, weight: .bold))
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(CSTheme.amber)
                    .cornerRadius(12)
                }
                .padding()
            }
            .navigationTitle("Add Fill-Up")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                odometerText = String(format: "%.0f", vm.effectiveOdometerKm)
            }
        }
    }

    private func fieldRow(_ label: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(CSTheme.textFont(size: 11, weight: .semibold))
                .foregroundColor(CSTheme.textSecondary)
            TextField(label, text: text)
                .keyboardType(keyboard)
                .padding(10)
                .background(CSTheme.surface)
                .cornerRadius(10)
                .foregroundColor(CSTheme.textPrimary)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(CSTheme.border, lineWidth: 1))
        }
    }
}

// MARK: - 3. Care Tab (Images 3 & 4)

struct CareTabView: View {
    @EnvironmentObject var vm: OBDViewModel
    @State private var mode = 0 // 0=Programmed, 1=Completed
    @State private var searchText = ""
    @State private var showAddKit = false

    private var filteredItems: [MaintenanceItem] {
        vm.maintenanceItems.filter { item in
            (mode == 0 ? !item.isCompleted : item.isCompleted) &&
            (searchText.isEmpty || item.title.localizedCaseInsensitiveContains(searchText))
        }
    }

    var body: some View {
        let odo = vm.effectiveOdometerKm
        let scheduled = vm.maintenanceItems.filter { !$0.isCompleted }
        let overdue = scheduled.filter { $0.isOverdue(currentOdometerKm: odo) }
        let completed = vm.maintenanceItems.filter { $0.isCompleted }
        let oilThisYear = completed.filter {
            $0.title.localizedCaseInsensitiveContains("Oil") &&
            Calendar.current.isDate($0.completedDate ?? Date.distantPast, equalTo: Date(), toGranularity: .year)
        }.count

        ZStack {
            CSTheme.background.ignoresSafeArea()
            VStack(spacing: 10) {
                TextField("Search maintenance...", text: $searchText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(CSTheme.surface)
                    .cornerRadius(12)
                    .foregroundColor(CSTheme.textPrimary)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(CSTheme.border, lineWidth: 1))
                    .padding(.horizontal, 12)
                    .padding(.top, 6)

                Picker("Mode", selection: $mode) {
                    Text("Programmed").tag(0)
                    Text("Completed").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)

                ScrollView {
                    VStack(spacing: 12) {
                        // Image 3 2x2 KPI Summary Cards
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            careKPICard(icon: "calendar", title: "Scheduled", count: scheduled.count, sub: "Odometer: \(Int(odo)) km")
                            careKPICard(icon: "exclamationmark.circle", title: "Overdue", count: overdue.count, sub: overdue.isEmpty ? "No overdue services" : "Attention needed")
                            careKPICard(icon: "checkmark.circle", title: "Completed", count: completed.count, sub: "Logged services")
                            careKPICard(icon: "drop.fill", title: "Oil Changes This Year", count: oilThisYear, sub: "i20 1.0 T-GDI")
                        }

                        if filteredItems.isEmpty {
                            Text(mode == 0 ? "No scheduled services." : "No completed services logged yet.")
                                .font(CSTheme.textFont(size: 13, weight: .regular))
                                .foregroundColor(CSTheme.textSecondary)
                                .padding(24)
                                .frame(maxWidth: .infinity)
                                .csCard()
                        } else {
                            ForEach(filteredItems) { item in
                                careItemCard(item, currentOdo: odo)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 16)
                }
            }
        }
        .navigationTitle("Care")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showAddKit = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .foregroundColor(CSTheme.amber)
                }
            }
        }
        .sheet(isPresented: $showAddKit) {
            SelectServiceKitSheet()
        }
    }

    private func careKPICard(icon: String, title: String, count: Int, sub: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(CSTheme.textFont(size: 14, weight: .semibold))
                    .foregroundColor(CSTheme.amber)
                    .frame(width: 28, height: 28)
                    .background(CSTheme.amberSoft)
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(CSTheme.textFont(size: 11.5, weight: .regular))
                        .foregroundColor(CSTheme.textSecondary)
                        .lineLimit(1)
                    Text("\(count)")
                        .font(CSTheme.headFont(size: 18, weight: .bold))
                        .foregroundColor(CSTheme.textPrimary)
                }
                Spacer()
            }
            Text(sub)
                .font(CSTheme.textFont(size: 10.5, weight: .regular))
                .foregroundColor(CSTheme.textSecondary)
                .lineLimit(1)
        }
        .padding(11)
        .csCard()
    }

    private func careItemCard(_ item: MaintenanceItem, currentOdo: Double) -> some View {
        let remKm = item.remainingKm(currentOdometerKm: currentOdo)
        let ratio = item.progressRatio(currentOdometerKm: currentOdo)
        let overdue = item.isOverdue(currentOdometerKm: currentOdo)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "wrench.and.screwdriver.fill")
                    .font(CSTheme.textFont(size: 14, weight: .regular))
                    .foregroundColor(CSTheme.amber)
                    .frame(width: 32, height: 32)
                    .background(CSTheme.amberSoft)
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(CSTheme.textFont(size: 15, weight: .bold))
                        .foregroundColor(CSTheme.textPrimary)
                    Text(item.vehicleName)
                        .font(CSTheme.textFont(size: 11.5, weight: .regular))
                        .foregroundColor(CSTheme.textSecondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    if item.isCompleted {
                        Text("DONE")
                            .font(CSTheme.textFont(size: 11, weight: .bold))
                            .foregroundColor(CSTheme.connectGreen)
                    } else {
                        Text(String(format: "%.0f km", remKm))
                            .font(CSTheme.headFont(size: 14, weight: .bold))
                            .foregroundColor(overdue ? CSTheme.disconnectRed : CSTheme.textPrimary)
                        Text(String(format: "%.0f km due", item.nextDueOdometerKm))
                            .font(CSTheme.textFont(size: 10.5, weight: .regular))
                            .foregroundColor(CSTheme.textSecondary)
                    }
                }
            }

            if !item.subTasks.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(item.subTasks, id: \.self) { task in
                            Text(task)
                                .font(CSTheme.textFont(size: 10.5, weight: .medium))
                                .foregroundColor(CSTheme.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(CSTheme.surfaceElevated)
                                .cornerRadius(8)
                        }
                    }
                }
            }

            if !item.isCompleted {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(CSTheme.textPrimary.opacity(0.08))
                        Capsule()
                            .fill(overdue ? CSTheme.disconnectRed : CSTheme.amber)
                            .frame(width: max(6, geo.size.width * ratio))
                    }
                }
                .frame(height: 5)

                HStack {
                    Spacer()
                    Button("Mark Completed") {
                        vm.completeMaintenanceItem(id: item.id, odometerKm: currentOdo)
                    }
                    .font(CSTheme.textFont(size: 11.5, weight: .bold))
                    .foregroundColor(CSTheme.amber)
                }
            }
        }
        .padding(12)
        .csCard()
        .contextMenu {
            Button("Delete", role: .destructive) {
                vm.deleteMaintenanceItem(id: item.id)
            }
        }
    }
}

// MARK: - Image 4 Select Type (Kit | All) Sheet

private struct SelectServiceKitSheet: View {
    @EnvironmentObject var vm: OBDViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var mode = 0 // 0=Kit, 1=All
    @State private var customTitle = ""
    @State private var customIntervalKm = "10000"

    var body: some View {
        NavigationView {
            ZStack {
                CSTheme.background.ignoresSafeArea()
                VStack(spacing: 12) {
                    Picker("Type", selection: $mode) {
                        Text("Kit").tag(0)
                        Text("All").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 14)
                    .padding(.top, 8)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            if mode == 0 {
                                Text("Suggested (\(ServiceKitTemplate.i20NLineTemplates.count))")
                                    .font(CSTheme.textFont(size: 12, weight: .semibold))
                                    .foregroundColor(CSTheme.textSecondary)

                                ForEach(ServiceKitTemplate.i20NLineTemplates) { kit in
                                    Button {
                                        vm.addMaintenanceItem(MaintenanceItem(
                                            title: kit.title,
                                            subTasks: kit.subTasks,
                                            intervalKm: kit.intervalKm,
                                            intervalMonths: kit.intervalMonths,
                                            lastDoneOdometerKm: vm.effectiveOdometerKm
                                        ))
                                        dismiss()
                                    } label: {
                                        VStack(alignment: .leading, spacing: 8) {
                                            HStack {
                                                Image(systemName: kit.iconName)
                                                    .foregroundColor(CSTheme.amber)
                                                VStack(alignment: .leading, spacing: 1) {
                                                    Text(kit.title)
                                                        .font(CSTheme.textFont(size: 15, weight: .bold))
                                                        .foregroundColor(CSTheme.textPrimary)
                                                    Text("Every \(kit.intervalMonths) months or \(Int(kit.intervalKm)) km")
                                                        .font(CSTheme.textFont(size: 11, weight: .regular))
                                                        .foregroundColor(CSTheme.textSecondary)
                                                }
                                                Spacer()
                                                Text(kit.badge)
                                                    .font(CSTheme.textFont(size: 11, weight: .semibold))
                                                    .foregroundColor(CSTheme.amber)
                                            }
                                            Text(kit.description)
                                                .font(CSTheme.textFont(size: 12.5, weight: .regular))
                                                .foregroundColor(CSTheme.textSecondary)
                                                .multilineTextAlignment(.leading)

                                            ForEach(kit.subTasks, id: \.self) { sub in
                                                HStack(spacing: 6) {
                                                    Image(systemName: "checkmark.circle.fill")
                                                        .font(CSTheme.textFont(size: 10, weight: .regular))
                                                        .foregroundColor(CSTheme.amber)
                                                    Text(sub)
                                                        .font(CSTheme.textFont(size: 11.5, weight: .regular))
                                                        .foregroundColor(CSTheme.textSecondary)
                                                }
                                            }
                                        }
                                        .padding(14)
                                        .csCard()
                                    }
                                }
                            } else {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("Custom Maintenance Task")
                                        .font(CSTheme.textFont(size: 14, weight: .bold))
                                        .foregroundColor(CSTheme.textPrimary)
                                    TextField("Task name (e.g. Wiper Blades)", text: $customTitle)
                                        .padding(10)
                                        .background(CSTheme.surfaceElevated)
                                        .cornerRadius(8)
                                        .foregroundColor(CSTheme.textPrimary)
                                    TextField("Interval (km)", text: $customIntervalKm)
                                        .keyboardType(.numberPad)
                                        .padding(10)
                                        .background(CSTheme.surfaceElevated)
                                        .cornerRadius(8)
                                        .foregroundColor(CSTheme.textPrimary)
                                    Button("Add Schedule") {
                                        guard !customTitle.isEmpty else { return }
                                        vm.addMaintenanceItem(MaintenanceItem(
                                            title: customTitle,
                                            intervalKm: Double(customIntervalKm) ?? 10000,
                                            lastDoneOdometerKm: vm.effectiveOdometerKm
                                        ))
                                        dismiss()
                                    }
                                    .font(CSTheme.textFont(size: 15, weight: .bold))
                                    .foregroundColor(.black)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(CSTheme.amber)
                                    .cornerRadius(10)
                                }
                                .padding(14)
                                .csCard()
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 16)
                    }
                }
            }
            .navigationTitle("Select Type")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

// MARK: - 4. Vehicle Tab (Garage + Diagnostics + Tools + Settings)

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
                        NavigationLink(destination: LiveDataChartView()) {
                            CSHomeTile(title: "Live Data", systemImage: "chart.xyaxis.line", tint: CSTheme.amber, compact: isLandscape)
                        }
                        NavigationLink(destination: AllSensorsView()) {
                            CSHomeTile(title: "All Sensors", systemImage: "list.bullet.rectangle.portrait", tint: CSTheme.amber, badge: "\(PIDRegistry.standardPIDs.count + vm.customPIDs.count)", compact: isLandscape)
                        }
                        NavigationLink(destination: DTCView()) {
                            CSHomeTile(title: "Trouble Codes", systemImage: "exclamationmark.triangle", tint: vm.dtcs.isEmpty ? CSTheme.amber : CSTheme.disconnectRed, badge: vm.dtcs.isEmpty ? nil : "\(vm.dtcs.count)", compact: isLandscape)
                        }
                        NavigationLink(destination: SpeedTestView()) {
                            CSHomeTile(title: "0–100 Timer", systemImage: "stopwatch", tint: CSTheme.amber, compact: isLandscape)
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
