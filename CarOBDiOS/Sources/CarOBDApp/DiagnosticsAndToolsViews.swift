import SwiftUI
import CoreLocation
import UniformTypeIdentifiers
import CarOBDCore

// MARK: - 1. Live Data Chart

struct LiveDataChartView: View {
    @EnvironmentObject var vm: OBDViewModel
    @State private var selectedKey = "STD_0C"
    @State private var selectedTitle = "Engine RPM"
    @State private var selectedUnit = "rpm"

    var body: some View {
        let samples = vm.sensorHistories[selectedKey] ?? (selectedKey == "STD_0C" ? vm.rpmHistory : [])
        ZStack {
            CSTheme.background.ignoresSafeArea()
            VStack(spacing: 12) {
                HStack {
                    Menu {
                        Section("Standard OBD-II") {
                            ForEach(PIDRegistry.standardPIDs) { pid in
                                Button(pid.name) {
                                    selectedKey = "STD_\(String(format: "%02X", pid.id))"
                                    selectedTitle = pid.name
                                    selectedUnit = pid.unit
                                }
                            }
                        }
                        Section("Calculated") {
                            Button("Calculated Boost (psi)") {
                                selectedKey = "CALC_BOOST"
                                selectedTitle = "Calculated Boost"
                                selectedUnit = "psi"
                            }
                        }
                        Section("Vehicle Custom PIDs") {
                            ForEach(vm.customPIDs) { pid in
                                Button(pid.shortName ?? pid.name) {
                                    selectedKey = "CUST_\(pid.id)"
                                    selectedTitle = pid.shortName ?? pid.name
                                    selectedUnit = pid.unitLabel
                                }
                            }
                        }
                    } label: {
                        HStack {
                            Image(systemName: "chart.xyaxis.line")
                                .foregroundColor(CSTheme.brandBlue)
                            Text(selectedTitle)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11))
                                .foregroundColor(CSTheme.textSecondary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .csCard(cornerRadius: 8)
                    }

                    Spacer()

                    Button {
                        vm.toggleDashboardPolling()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: vm.isDashboardPolling ? "pause.fill" : "play.fill")
                            Text(vm.isDashboardPolling ? "Pause" : "Start")
                                .font(.system(size: 13, weight: .bold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(vm.isConnected ? (vm.isDashboardPolling ? CSTheme.warningAmber : CSTheme.connectGreen) : CSTheme.surfaceElevated)
                        .cornerRadius(8)
                    }
                    .disabled(!vm.isConnected)
                }
                .padding(.horizontal, 12)

                CSLineChartCard(
                    title: selectedTitle,
                    values: samples,
                    color: CSTheme.brandBlue,
                    unit: selectedUnit
                )
                .padding(.horizontal, 12)

                let minV = samples.min() ?? 0
                let maxV = samples.max() ?? 0
                let avgV = samples.isEmpty ? 0 : samples.reduce(0, +) / Double(samples.count)
                let curV = samples.last ?? 0

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    CSDigitalTile(title: "CURRENT", value: String(format: "%.2f", curV), unit: selectedUnit, accent: CSTheme.brandBlue)
                    CSDigitalTile(title: "AVERAGE", value: String(format: "%.2f", avgV), unit: selectedUnit, accent: CSTheme.cyanAccent)
                    CSDigitalTile(title: "MINIMUM", value: String(format: "%.2f", minV), unit: selectedUnit, accent: CSTheme.connectGreen)
                    CSDigitalTile(title: "MAXIMUM", value: String(format: "%.2f", maxV), unit: selectedUnit, accent: CSTheme.warningAmber)
                }
                .padding(.horizontal, 12)

                Spacer()
            }
            .padding(.top, 10)
        }
        .navigationTitle("Live data")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 2. All Sensors

struct AllSensorsView: View {
    @EnvironmentObject var vm: OBDViewModel
    @State private var searchText = ""
    @State private var ecuFilter = "All"

    private var ecuCategories: [String] {
        ["All", "Standard OBD-II", "Calculated"] + Array(Set(vm.customPIDs.map(\.ecuCategory))).sorted()
    }

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    TextField("Search sensor or PID...", text: $searchText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(CSTheme.surface)
                        .cornerRadius(8)
                        .foregroundColor(.white)

                    Picker("ECU", selection: $ecuFilter) {
                        ForEach(ecuCategories, id: \.self) { cat in
                            Text(cat).tag(cat)
                        }
                    }
                    .pickerStyle(.menu)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(CSTheme.surface)
                    .cornerRadius(8)
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)

                HStack(spacing: 10) {
                    Button {
                        vm.toggleDashboardPolling()
                    } label: {
                        Label(vm.isDashboardPolling ? "Stop Live Poll" : "Poll All Live", systemImage: vm.isDashboardPolling ? "stop.fill" : "play.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(vm.isConnected ? (vm.isDashboardPolling ? CSTheme.disconnectRed : CSTheme.connectGreen) : CSTheme.surfaceElevated)
                            .cornerRadius(8)
                    }
                    .disabled(!vm.isConnected)

                    Button {
                        vm.pollAllCustomPIDsOnce(ecuFilter: (ecuFilter == "Standard OBD-II" || ecuFilter == "Calculated") ? "All" : ecuFilter)
                    } label: {
                        Text("Refresh")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 90, height: 36)
                            .background(CSTheme.brandBlue)
                            .cornerRadius(8)
                    }
                    .disabled(!vm.isConnected)
                }
                .padding(.horizontal, 12)

                ScrollView {
                    LazyVStack(spacing: 6) {
                        if ecuFilter == "All" || ecuFilter == "Standard OBD-II" {
                            let filteredStd = PIDRegistry.standardPIDs.filter {
                                searchText.isEmpty || $0.name.localizedCaseInsensitiveContains(searchText) || $0.command.localizedCaseInsensitiveContains(searchText)
                            }
                            if !filteredStd.isEmpty {
                                sectionHeader("Standard OBD-II (\(filteredStd.count))")
                                ForEach(filteredStd) { pid in
                                    let val = vm.liveValues[pid.id]
                                    sensorRow(
                                        name: pid.name,
                                        meta: "OBD-II • \(pid.command)",
                                        valueText: val != nil ? String(format: "%.2f %@", val!, pid.unit) : "--"
                                    )
                                }
                            }
                        }

                        if ecuFilter == "All" || ecuFilter == "Calculated" {
                            let calcItems = vm.calculatedSnapshot.valuesByName.sorted { $0.key < $1.key }.filter {
                                searchText.isEmpty || $0.key.localizedCaseInsensitiveContains(searchText)
                            }
                            if !calcItems.isEmpty {
                                sectionHeader("Calculated Sensors (\(calcItems.count))")
                                ForEach(calcItems, id: \.key) { item in
                                    sensorRow(
                                        name: item.key,
                                        meta: "Virtual / Speed-Density",
                                        valueText: String(format: "%.2f", item.value)
                                    )
                                }
                            }
                        }

                        if ecuFilter != "Standard OBD-II" && ecuFilter != "Calculated" {
                            let filteredCustom = vm.customPIDs.filter { pid in
                                (ecuFilter == "All" || pid.ecuCategory == ecuFilter) &&
                                (searchText.isEmpty || pid.name.localizedCaseInsensitiveContains(searchText) || pid.command.localizedCaseInsensitiveContains(searchText))
                            }
                            if !filteredCustom.isEmpty {
                                sectionHeader("Vehicle Extended PIDs (\(filteredCustom.count))")
                                ForEach(filteredCustom) { pid in
                                    Button {
                                        vm.queryCustomPID(pid)
                                    } label: {
                                        let val = vm.customValues[pid.id]
                                        sensorRow(
                                            name: pid.shortName ?? pid.name,
                                            meta: "\(pid.effectiveHeader) • \(pid.command) • SBI:\(pid.sbi ?? 0)",
                                            valueText: val != nil ? vm.formattedValue(val!, unitCode: pid.units).text : (vm.isConnected ? "Tap" : "--")
                                        )
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 16)
                }
            }
        }
        .navigationTitle("All sensors")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func sectionHeader(_ text: String) -> some View {
        HStack {
            Text(text.uppercased())
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(CSTheme.brandBlue)
            Spacer()
        }
        .padding(.top, 8)
        .padding(.bottom, 2)
    }

    private func sensorRow(name: String, meta: String, valueText: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text(meta)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(CSTheme.textSecondary)
            }
            Spacer()
            Text(valueText)
                .font(.system(size: 14, weight: .bold, design: .monospaced))
                .foregroundColor(valueText == "--" ? CSTheme.textSecondary : CSTheme.cyanAccent)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .csCard(cornerRadius: 8)
    }
}

// MARK: - 3. Diagnostic Trouble Codes (DTC)

struct DTCView: View {
    @EnvironmentObject var vm: OBDViewModel
    @State private var showClearConfirm = false

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    Button {
                        vm.readDTCs()
                    } label: {
                        Label("Read DTCs", systemImage: "magnifyingglass")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(vm.isConnected ? CSTheme.brandBlue : CSTheme.surfaceElevated)
                            .cornerRadius(8)
                    }
                    .disabled(!vm.isConnected)

                    Button {
                        showClearConfirm = true
                    } label: {
                        Label("Clear", systemImage: "trash")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 110, height: 42)
                            .background(vm.isConnected ? CSTheme.disconnectRed : CSTheme.surfaceElevated)
                            .cornerRadius(8)
                    }
                    .disabled(!vm.isConnected)
                }
                .padding(.horizontal, 12)
                .padding(.top, 10)

                if vm.settings.safeReadOnlyMode {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.shield.fill")
                            .foregroundColor(CSTheme.connectGreen)
                        Text("Safe Read-Only Mode is ON. Clearing DTCs requires unlocking writes in Settings -> Safety Guard.")
                            .font(.system(size: 11))
                            .foregroundColor(CSTheme.textSecondary)
                    }
                    .padding(10)
                    .csCard(cornerRadius: 8, borderColor: CSTheme.connectGreen.opacity(0.4))
                    .padding(.horizontal, 12)
                }

                ScrollView {
                    VStack(spacing: 10) {
                        if vm.ecuDTCs.isEmpty && vm.dtcs.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "checkmark.shield")
                                    .font(.system(size: 36))
                                    .foregroundColor(CSTheme.textSecondary)
                                Text("Tap Read DTCs to scan Engine, ABS, Cluster, BCM, MDPS, and FATC.")
                                    .font(.system(size: 13))
                                    .foregroundColor(CSTheme.textSecondary)
                                    .multilineTextAlignment(.center)
                            }
                            .padding(30)
                            .frame(maxWidth: .infinity)
                            .csCard()
                        } else if !vm.ecuDTCs.isEmpty {
                            ForEach(vm.ecuDTCs) { ecu in
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text("\(ecu.header) • \(ecu.ecuName)")
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundColor(.white)
                                        Spacer()
                                        Text(ecu.dtcs.isEmpty ? "OK" : "\(ecu.dtcs.count) FAULT")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(ecu.dtcs.isEmpty ? CSTheme.connectGreen : CSTheme.disconnectRed)
                                    }
                                    if ecu.dtcs.isEmpty {
                                        Text("No trouble codes found.")
                                            .font(.system(size: 12))
                                            .foregroundColor(CSTheme.textSecondary)
                                    } else {
                                        ForEach(ecu.dtcs) { dtc in
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(dtc.code)
                                                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                                                    .foregroundColor(CSTheme.disconnectRed)
                                                Text(dtc.description)
                                                    .font(.system(size: 12))
                                                    .foregroundColor(.white)
                                            }
                                            .padding(8)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(Color.black.opacity(0.25))
                                            .cornerRadius(6)
                                        }
                                    }
                                }
                                .padding(12)
                                .csCard()
                            }
                        } else {
                            ForEach(vm.dtcs) { dtc in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(dtc.code)
                                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                                        .foregroundColor(CSTheme.disconnectRed)
                                    Text(dtc.description)
                                        .font(.system(size: 13))
                                        .foregroundColor(.white)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .csCard()
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 16)
                }
            }
        }
        .navigationTitle("Diagnostic trouble codes")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Clear all DTCs?", isPresented: $showClearConfirm) {
            Button("Clear DTCs", role: .destructive) { vm.clearDTCs() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This resets Check Engine light and readiness monitors across ECUs. Ensure ignition is ON and engine is OFF.")
        }
    }
}

// MARK: - 4. Freeze Frame

struct FreezeFrameView: View {
    @EnvironmentObject var vm: OBDViewModel

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            VStack(spacing: 12) {
                Button {
                    vm.readFreezeFrame()
                } label: {
                    Label("Read Freeze Frame (Mode 02)", systemImage: "snowflake")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(vm.isConnected ? CSTheme.brandBlue : CSTheme.surfaceElevated)
                        .cornerRadius(8)
                }
                .disabled(!vm.isConnected)
                .padding(.horizontal, 12)
                .padding(.top, 10)

                ScrollView {
                    VStack(spacing: 8) {
                        if vm.freezeFrameValues.isEmpty {
                            Text("No freeze frame snapshot loaded.")
                                .font(.system(size: 13))
                                .foregroundColor(CSTheme.textSecondary)
                                .padding(24)
                                .frame(maxWidth: .infinity)
                                .csCard()
                        } else {
                            ForEach(vm.freezeFrameValues, id: \.pid.id) { item in
                                HStack {
                                    Text(item.pid.name)
                                        .font(.system(size: 14))
                                        .foregroundColor(.white)
                                    Spacer()
                                    Text(String(format: "%.2f %@", item.value, item.pid.unit))
                                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                                        .foregroundColor(CSTheme.cyanAccent)
                                }
                                .padding(12)
                                .csCard(cornerRadius: 8)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }
        }
        .navigationTitle("Freeze frame")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 5. Emission Tests

struct EmissionTestsView: View {
    @EnvironmentObject var vm: OBDViewModel

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            VStack(spacing: 12) {
                Button {
                    vm.readReadiness()
                } label: {
                    Label("Check Emission Readiness", systemImage: "smoke")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(vm.isConnected ? CSTheme.connectGreen : CSTheme.surfaceElevated)
                        .cornerRadius(8)
                }
                .disabled(!vm.isConnected)
                .padding(.horizontal, 12)
                .padding(.top, 10)

                ScrollView {
                    VStack(spacing: 10) {
                        if let report = vm.readinessReport {
                            VStack(spacing: 8) {
                                HStack {
                                    Text("MIL (Check Engine Light)")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(.white)
                                    Spacer()
                                    Text(report.milOn ? "ON (\(report.dtcCount) DTCs)" : "OFF (\(report.dtcCount) DTCs)")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(report.milOn ? CSTheme.disconnectRed : CSTheme.connectGreen)
                                }
                                HStack {
                                    Text("Ignition Type")
                                        .font(.system(size: 13))
                                        .foregroundColor(CSTheme.textSecondary)
                                    Spacer()
                                    Text(report.isCompressionIgnition ? "Compression (Diesel)" : "Spark (Petrol)")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundColor(.white)
                                }
                            }
                            .padding(12)
                            .csCard()

                            ForEach(report.monitors) { mon in
                                HStack {
                                    Text(mon.name)
                                        .font(.system(size: 14))
                                        .foregroundColor(.white)
                                    Spacer()
                                    if !mon.supported {
                                        Text("N/A")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundColor(CSTheme.textSecondary)
                                    } else {
                                        Text(mon.ready ? "READY" : "NOT READY")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundColor(mon.ready ? CSTheme.connectGreen : CSTheme.warningAmber)
                                    }
                                }
                                .padding(12)
                                .csCard(cornerRadius: 8)
                            }
                        } else {
                            Text("Tap Check Emission Readiness to inspect MIL & OBD-II readiness monitors.")
                                .font(.system(size: 13))
                                .foregroundColor(CSTheme.textSecondary)
                                .padding(24)
                                .frame(maxWidth: .infinity)
                                .csCard()
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }
        }
        .navigationTitle("Emission tests")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 6. Mode 06

struct Mode06View: View {
    @EnvironmentObject var vm: OBDViewModel

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            VStack(spacing: 12) {
                Button {
                    vm.readMode06()
                } label: {
                    Label("Read Mode 06 Monitors", systemImage: "checklist")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background(vm.isConnected ? CSTheme.brandBlue : CSTheme.surfaceElevated)
                        .cornerRadius(8)
                }
                .disabled(!vm.isConnected)
                .padding(.horizontal, 12)
                .padding(.top, 10)

                ScrollView {
                    VStack(spacing: 8) {
                        if vm.mode06Tests.isEmpty {
                            Text("No Mode 06 monitor results loaded.")
                                .font(.system(size: 13))
                                .foregroundColor(CSTheme.textSecondary)
                                .padding(24)
                                .frame(maxWidth: .infinity)
                                .csCard()
                        } else {
                            ForEach(vm.mode06Tests) { item in
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.label)
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundColor(.white)
                                        Text(String(format: "Val %.0f  (Min %.0f - Max %.0f)", item.rawValue, item.minLimit, item.maxLimit))
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundColor(CSTheme.textSecondary)
                                    }
                                    Spacer()
                                    Text(item.passed ? "PASS" : "FAIL")
                                        .font(.system(size: 12, weight: .bold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background((item.passed ? CSTheme.connectGreen : CSTheme.disconnectRed).opacity(0.2))
                                        .foregroundColor(item.passed ? CSTheme.connectGreen : CSTheme.disconnectRed)
                                        .cornerRadius(6)
                                }
                                .padding(12)
                                .csCard(cornerRadius: 8)
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                }
            }
        }
        .navigationTitle("Mode 06")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 7. Statistics & Trips

struct StatisticsView: View {
    @EnvironmentObject var vm: OBDViewModel
    @State private var selectedTrip: TripRecord?

    var body: some View {
        let eng = vm.calculatedEngine
        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    bucketCard(title: "Current Trip", bucket: eng.tripBucket, price: eng.fuelPricePerLiter)
                    bucketCard(title: "Today", bucket: eng.todayBucket, price: eng.fuelPricePerLiter)
                    bucketCard(title: "This Week", bucket: eng.weekBucket, price: eng.fuelPricePerLiter)
                    bucketCard(title: "All-Time Total", bucket: eng.totalBucket, price: eng.fuelPricePerLiter)

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Point A → Point B Trips (\(vm.savedTrips.count))")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                            Spacer()
                            Button(vm.activeTrip.isActive ? "End & Save" : "Start Trip") {
                                if vm.activeTrip.isActive {
                                    vm.finishAndSaveTrip()
                                } else {
                                    vm.startTrip()
                                }
                            }
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(CSTheme.brandBlue)
                        }

                        if vm.activeTrip.isActive {
                            Text(String(format: "Active: %.2f km • %d stops", vm.activeTrip.distanceKm, vm.activeTrip.stopsCount))
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(CSTheme.connectGreen)
                        }

                        if vm.savedTrips.isEmpty {
                            Text("Trips auto-start when live polling begins and record distance, idle time, stops, fuel economy, and GPS route.")
                                .font(.system(size: 12))
                                .foregroundColor(CSTheme.textSecondary)
                        } else {
                            ForEach(vm.savedTrips) { trip in
                                Button {
                                    selectedTrip = trip
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text("\(trip.startPlace) → \(trip.endPlace)")
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundColor(.white)
                                                .lineLimit(1)
                                            Spacer()
                                            Text(String(format: "%.1f km", trip.distanceKm))
                                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                                .foregroundColor(CSTheme.brandBlue)
                                        }
                                        Text(String(format: "Max %.0f km/h • Avg %.0f km/h • %.1f km/L • %d stops", trip.maxSpeedKmh, trip.avgSpeedKmh, trip.avgKmPerLiter, trip.stopsCount))
                                            .font(.system(size: 11))
                                            .foregroundColor(CSTheme.textSecondary)
                                    }
                                    .padding(10)
                                    .background(Color.black.opacity(0.25))
                                    .cornerRadius(8)
                                }
                            }
                        }
                    }
                    .padding(12)
                    .csCard()
                }
                .padding(12)
            }
        }
        .navigationTitle("Statistics")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedTrip) { trip in
            TripSummarySheet(trip: trip)
        }
    }

    private func bucketCard(title: String, bucket: FuelDistanceBucket, price: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(.white)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                CSDigitalTile(title: "DISTANCE", value: String(format: "%.2f", bucket.distanceKm), unit: "km", accent: CSTheme.cyanAccent)
                CSDigitalTile(title: "AVG ECONOMY", value: String(format: "%.1f", bucket.avgKmPerLiter), unit: "km/L", accent: CSTheme.connectGreen)
                CSDigitalTile(title: "FUEL USED", value: String(format: "%.2f", bucket.fuelLiters), unit: "L", accent: CSTheme.warningAmber)
                CSDigitalTile(title: "EST. COST", value: String(format: "%.0f", bucket.fuelCost(pricePerLiter: price)), unit: "", accent: .white)
            }
        }
        .padding(12)
        .csCard()
    }
}

struct TripSummarySheet: View {
    @Environment(\.dismiss) private var dismiss
    let trip: TripRecord

    var body: some View {
        NavigationView {
            List {
                if !trip.routePoints.isEmpty {
                    RouteMapView(
                        coordinates: trip.routePoints.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) },
                        startTitle: "Point A: \(trip.startPlace)",
                        endTitle: "Point B: \(trip.endPlace)"
                    )
                    .frame(height: 240)
                    .listRowInsets(EdgeInsets())
                }
                Section("Route & Timing") {
                    HStack { Text("From"); Spacer(); Text(trip.startPlace).foregroundColor(.secondary) }
                    HStack { Text("To"); Spacer(); Text(trip.endPlace).foregroundColor(.secondary) }
                    HStack { Text("Distance"); Spacer(); Text(String(format: "%.2f km", trip.distanceKm)) }
                    HStack { Text("Driving / Idle"); Spacer(); Text("\(Int(trip.drivingSeconds / 60))m / \(Int(trip.idleSeconds / 60))m") }
                    HStack { Text("Starts & Stops"); Spacer(); Text("\(trip.stopsCount) stops") }
                }
                Section("Speed & Economy") {
                    HStack { Text("Max Speed"); Spacer(); Text(String(format: "%.1f km/h", trip.maxSpeedKmh)) }
                    HStack { Text("Avg Speed"); Spacer(); Text(String(format: "%.1f km/h", trip.avgSpeedKmh)) }
                    HStack { Text("Avg Economy"); Spacer(); Text(String(format: "%.2f km/L (%.1f L/100km)", trip.avgKmPerLiter, trip.avgLPer100Km)) }
                    HStack { Text("Fuel Used"); Spacer(); Text(String(format: "%.2f L", trip.fuelUsedLiters)) }
                }
                Section("Engine & Driving Behavior") {
                    HStack { Text("Max RPM / Boost"); Spacer(); Text(String(format: "%.0f rpm / %.1f psi", trip.maxRPM, trip.maxBoostPsi)) }
                    HStack { Text("Max Coolant / Oil"); Spacer(); Text(String(format: "%.0f°C / %.0f°C", trip.maxCoolantC, trip.maxOilTempC)) }
                    HStack { Text("Elevation Gain"); Spacer(); Text(String(format: "+%.0f m", trip.elevationGainMeters)) }
                    HStack { Text("Rapid Accel / Harsh Brake"); Spacer(); Text("\(trip.rapidAccelCount) / \(trip.harshBrakingCount)") }
                }
            }
            .navigationTitle("Trip Summary")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

// MARK: - 8. Acceleration Tests

struct SpeedTestView: View {
    @EnvironmentObject var vm: OBDViewModel

    var body: some View {
        let speedConv = vm.formattedValue(vm.liveValues[0x0D] ?? 0, unitCode: 1)
        ZStack {
            CSTheme.background.ignoresSafeArea()
            VStack(spacing: 14) {
                VStack(spacing: 6) {
                    Text("CURRENT SPEED")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(CSTheme.textSecondary)
                    Text(String(format: "%.0f", speedConv.value))
                        .font(.system(size: 56, weight: .bold, design: .monospaced))
                        .foregroundColor(CSTheme.cyanAccent)
                    Text(speedConv.unit)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(CSTheme.textSecondary)
                    Text("STATUS: \(vm.accelTimer.state.rawValue.uppercased())")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(CSTheme.warningAmber)
                        .padding(.top, 4)
                }
                .padding(20)
                .frame(maxWidth: .infinity)
                .csCard()

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    CSDigitalTile(
                        title: "0 – 60 KM/H",
                        value: vm.accelTimer.time0To60.map { String(format: "%.2f", $0) } ?? "--.--",
                        unit: "s",
                        accent: CSTheme.connectGreen
                    )
                    CSDigitalTile(
                        title: "0 – 100 KM/H",
                        value: vm.accelTimer.time0To100.map { String(format: "%.2f", $0) } ?? "--.--",
                        unit: "s",
                        accent: CSTheme.brandBlue
                    )
                    CSDigitalTile(
                        title: "60 – 100 KM/H",
                        value: vm.accelTimer.time60To100.map { String(format: "%.2f", $0) } ?? "--.--",
                        unit: "s",
                        accent: CSTheme.warningAmber
                    )
                    CSDigitalTile(
                        title: "ENGINE RPM",
                        value: String(format: "%.0f", vm.liveValues[0x0C] ?? 0),
                        unit: "rpm",
                        accent: .white
                    )
                }

                HStack(spacing: 10) {
                    Button {
                        if !vm.isDashboardPolling && vm.isConnected {
                            vm.toggleDashboardPolling()
                        }
                        vm.accelTimer.arm()
                    } label: {
                        Text("ARM TIMER")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(CSTheme.connectGreen)
                            .cornerRadius(8)
                    }

                    Button {
                        vm.accelTimer.reset()
                    } label: {
                        Text("RESET")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 110, height: 46)
                            .background(CSTheme.surfaceElevated)
                            .cornerRadius(8)
                    }
                }

                Spacer()
            }
            .padding(12)
        }
        .navigationTitle("Acceleration tests")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 9. Data Recording & Import

struct DataRecordingView: View {
    @EnvironmentObject var vm: OBDViewModel
    @State private var showShare = false
    @State private var shareURL: URL?
    @State private var showRouteMap = false
    @State private var showCSVImporter = false
    @State private var showDashboardImporter = false
    @State private var importStatus: String?

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    VStack(spacing: 10) {
                        HStack {
                            Text("Live CSV & GPX Recorder")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(.white)
                            Spacer()
                            Text("\(vm.recordedSampleCount) samples")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(CSTheme.cyanAccent)
                        }

                        Toggle("Record GPS Coordinates & GPX", isOn: Binding(
                            get: { vm.gpsEnabled },
                            set: { vm.toggleGPS($0) }
                        ))
                        .foregroundColor(.white)

                        Button {
                            if vm.isRecordingCSV {
                                vm.stopCSVRecording()
                            } else {
                                vm.startCSVRecording()
                            }
                        } label: {
                            Label(vm.isRecordingCSV ? "Stop & Save Recording" : "Start Recording", systemImage: vm.isRecordingCSV ? "stop.circle.fill" : "record.circle")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(vm.isRecordingCSV ? CSTheme.disconnectRed : CSTheme.connectGreen)
                                .cornerRadius(8)
                        }

                        if !vm.recordedRouteCoordinates.isEmpty {
                            Button("View GPS Route Map (\(vm.recordedRouteCoordinates.count) pts)") {
                                showRouteMap = true
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(CSTheme.brandBlue)
                        }
                        if let csvURL = vm.lastCSVURL {
                            Button("Share CSV (\(csvURL.lastPathComponent))") {
                                shareURL = csvURL
                                showShare = true
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(CSTheme.cyanAccent)
                        }
                        if let gpxURL = vm.lastGPXURL {
                            Button("Share GPX (\(gpxURL.lastPathComponent))") {
                                shareURL = gpxURL
                                showShare = true
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(CSTheme.cyanAccent)
                        }
                    }
                    .padding(12)
                    .csCard()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Import Telemetry / Dashboard")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)

                        HStack(spacing: 10) {
                            Button("Import .csv Log") { showCSVImporter = true }
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(CSTheme.brandBlue)
                                .cornerRadius(8)

                            Button("Import dashboard.json") { showDashboardImporter = true }
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(CSTheme.surfaceElevated)
                                .cornerRadius(8)
                        }

                        if let status = importStatus {
                            Text(status)
                                .font(.system(size: 12))
                                .foregroundColor(CSTheme.connectGreen)
                        }

                        ForEach(vm.importedLogs) { log in
                            NavigationLink(destination: CSVReplayView(log: log)) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(log.filename)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(CSTheme.textPrimary)
                                        Text("\(log.samples.count) rows • \(log.columns.count) sensors • \(Int(log.durationSeconds))s")
                                            .font(.system(size: 11))
                                            .foregroundColor(CSTheme.textSecondary)
                                    }
                                    Spacer()
                                    Text("Replay")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(CSTheme.iconBlue)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 11))
                                        .foregroundColor(CSTheme.textSecondary)
                                }
                                .padding(10)
                                .background(CSTheme.surfaceElevated)
                                .cornerRadius(6)
                            }
                        }
                    }
                    .padding(12)
                    .csCard()
                }
                .padding(12)
            }
        }
        .navigationTitle("Data recording")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showShare) {
            if let url = shareURL {
                CSShareSheet(items: [url])
            }
        }
        .sheet(isPresented: $showRouteMap) {
            NavigationView {
                RouteMapView(coordinates: vm.recordedRouteCoordinates)
                    .navigationTitle("Recorded GPS Route")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showRouteMap = false }
                        }
                    }
            }
        }
        .fileImporter(isPresented: $showCSVImporter, allowedContentTypes: [.commaSeparatedText, .plainText], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first {
                if let log = vm.importTelemetryCSV(from: url) {
                    importStatus = "Imported \(log.filename): \(log.samples.count) rows."
                } else {
                    importStatus = "Failed to parse CSV file."
                }
            }
        }
        .fileImporter(isPresented: $showDashboardImporter, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first {
                if let res = vm.importDashboardLayout(from: url) {
                    importStatus = "Imported \(res.widgetsCount) widgets across \(res.pagesCount) pages."
                } else {
                    importStatus = "Failed to import dashboard.json."
                }
            }
        }
    }
}

// MARK: - Interactive CSV Replay Viewer

struct CSVReplayView: View {
    let log: ImportedTelemetryLog
    @State private var selectedColumn: String = ""
    @State private var currentIndex: Int = 0
    @State private var isPlaying: Bool = false
    @State private var playbackSpeed: Int = 1
    @State private var playbackTask: Task<Void, Never>?

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    private var activeColumn: String {
        if !selectedColumn.isEmpty && log.columns.contains(selectedColumn) {
            return selectedColumn
        }
        return log.columns.first ?? ""
    }

    private var seriesValues: [Double] {
        log.samples.map { $0.values[activeColumn] ?? 0 }
    }

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            VStack(spacing: 10) {
                HStack {
                    Menu {
                        ForEach(log.columns, id: \.self) { col in
                            Button(col) { selectedColumn = col }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "chart.xyaxis.line")
                                .foregroundColor(CSTheme.iconBlue)
                            Text(activeColumn.isEmpty ? "No Columns" : activeColumn)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(CSTheme.textPrimary)
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10))
                                .foregroundColor(CSTheme.textSecondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .csCard(cornerRadius: 8)
                    }

                    Spacer()

                    if currentIndex < log.samples.count {
                        Text(Self.timeFormatter.string(from: log.samples[currentIndex].timestamp))
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundColor(CSTheme.cyanAccent)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)

                // Interactive Chart with Scrubber Cursor
                replayChartCard
                    .padding(.horizontal, 12)

                // Timeline Scrubber & Playback Controls
                VStack(spacing: 8) {
                    Slider(
                        value: Binding(
                            get: { Double(currentIndex) },
                            set: { newVal in
                                stopPlayback()
                                currentIndex = max(0, min(max(0, log.samples.count - 1), Int(newVal.rounded())))
                            }
                        ),
                        in: 0...Double(max(1, log.samples.count - 1)),
                        step: 1
                    )
                    .accentColor(CSTheme.brandBlue)

                    HStack(spacing: 12) {
                        Button {
                            stopPlayback()
                            currentIndex = max(0, currentIndex - 1)
                        } label: {
                            Image(systemName: "backward.frame.fill")
                                .font(.system(size: 16))
                                .foregroundColor(CSTheme.textPrimary)
                                .frame(width: 40, height: 34)
                                .csCard(cornerRadius: 6)
                        }

                        Button {
                            if isPlaying {
                                stopPlayback()
                            } else {
                                startPlayback()
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                Text(isPlaying ? "Pause" : "Play")
                                    .font(.system(size: 13, weight: .bold))
                            }
                            .foregroundColor(.white)
                            .frame(width: 92, height: 34)
                            .background(isPlaying ? CSTheme.warningAmber : CSTheme.brandBlue)
                            .cornerRadius(6)
                        }

                        Button {
                            stopPlayback()
                            currentIndex = min(max(0, log.samples.count - 1), currentIndex + 1)
                        } label: {
                            Image(systemName: "forward.frame.fill")
                                .font(.system(size: 16))
                                .foregroundColor(CSTheme.textPrimary)
                                .frame(width: 40, height: 34)
                                .csCard(cornerRadius: 6)
                        }

                        Spacer()

                        Button("\(playbackSpeed)x") {
                            playbackSpeed = playbackSpeed == 1 ? 2 : (playbackSpeed == 2 ? 5 : 1)
                        }
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(CSTheme.iconBlue)
                        .frame(width: 44, height: 34)
                        .csCard(cornerRadius: 6)

                        Text("\(currentIndex + 1)/\(max(1, log.samples.count))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(CSTheme.textSecondary)
                    }
                }
                .padding(10)
                .csCard()
                .padding(.horizontal, 12)

                // Scrubbed Sample Sensor Values
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        if currentIndex < log.samples.count {
                            let sample = log.samples[currentIndex]
                            ForEach(log.columns, id: \.self) { col in
                                let val = sample.values[col]
                                CSDigitalTile(
                                    title: col.uppercased(),
                                    value: val != nil ? String(format: "%.2f", val!) : "--",
                                    unit: "",
                                    accent: col == activeColumn ? CSTheme.brandBlue : CSTheme.cyanAccent
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 16)
                }
            }
        }
        .navigationTitle(log.filename)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if selectedColumn.isEmpty, let first = log.columns.first {
                selectedColumn = first
            }
        }
        .onDisappear {
            stopPlayback()
        }
    }

    private var replayChartCard: some View {
        let pts = seriesValues
        let curVal = (currentIndex < pts.count) ? pts[currentIndex] : 0
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(activeColumn)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(CSTheme.textPrimary)
                    .lineLimit(1)
                Spacer()
                Text(String(format: "%.2f", curVal))
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundColor(CSTheme.iconBlue)
            }
            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(red: 0.05, green: 0.07, blue: 0.10))
                    if pts.count >= 2 {
                        let minV = pts.min() ?? 0
                        let maxV = pts.max() ?? 1
                        let span = max(1e-3, maxV - minV)

                        Path { p in
                            for (idx, val) in pts.enumerated() {
                                let x = geo.size.width * CGFloat(idx) / CGFloat(max(1, pts.count - 1))
                                let y = geo.size.height - ((CGFloat(val - minV) / CGFloat(span)) * (geo.size.height - 14) + 7)
                                if idx == 0 { p.move(to: CGPoint(x: x, y: y)) }
                                else { p.addLine(to: CGPoint(x: x, y: y)) }
                            }
                        }
                        .stroke(CSTheme.iconBlue, lineWidth: 2)

                        let cx = geo.size.width * CGFloat(currentIndex) / CGFloat(max(1, pts.count - 1))
                        let cy = geo.size.height - ((CGFloat(curVal - minV) / CGFloat(span)) * (geo.size.height - 14) + 7)
                        Path { p in
                            p.move(to: CGPoint(x: cx, y: 0))
                            p.addLine(to: CGPoint(x: cx, y: geo.size.height))
                        }
                        .stroke(CSTheme.warningAmber, lineWidth: 1.5)

                        Circle()
                            .fill(CSTheme.warningAmber)
                            .frame(width: 8, height: 8)
                            .position(x: cx, y: cy)
                    }
                }
            }
            .frame(height: 120)
        }
        .padding(10)
        .csCard()
    }

    private func startPlayback() {
        guard log.samples.count > 1 else { return }
        if currentIndex >= log.samples.count - 1 { currentIndex = 0 }
        isPlaying = true
        playbackTask = Task {
            while !Task.isCancelled, currentIndex < log.samples.count - 1 {
                let stepNs = UInt64(200_000_000 / max(1, playbackSpeed))
                try? await Task.sleep(nanoseconds: stepNs)
                if Task.isCancelled { break }
                currentIndex += 1
            }
            isPlaying = false
        }
    }

    private func stopPlayback() {
        playbackTask?.cancel()
        playbackTask = nil
        isPlaying = false
    }
}

// MARK: - 10. ECU Identifiers

struct ECUInfoView: View {
    @EnvironmentObject var vm: OBDViewModel

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    HStack(spacing: 10) {
                        Button("Read Mode 09") { vm.readMode09() }
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(vm.isConnected ? CSTheme.brandBlue : CSTheme.surfaceElevated)
                            .cornerRadius(8)
                            .disabled(!vm.isConnected)

                        Button("Probe ECUs") { vm.scanSupportedPIDsAndECUs() }
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(vm.isConnected ? CSTheme.connectGreen : CSTheme.surfaceElevated)
                            .cornerRadius(8)
                            .disabled(!vm.isConnected)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Vehicle Information (Mode 09)")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                        infoRow("VIN", vm.mode09Info?.vin ?? vm.vin)
                        infoRow("Adapter", vm.adapterInfo.isEmpty ? "-" : vm.adapterInfo)
                        if let info = vm.mode09Info {
                            if !info.calibrationIDs.isEmpty {
                                infoRow("Calibration IDs", info.calibrationIDs.joined(separator: ", "))
                            }
                            if !info.ecuNames.isEmpty {
                                infoRow("ECU Names", info.ecuNames.joined(separator: ", "))
                            }
                        }
                    }
                    .padding(12)
                    .csCard()

                    VStack(alignment: .leading, spacing: 8) {
                        Text("CAN ECU Probe Results")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                        if vm.ecuProbeResults.isEmpty {
                            Text("Tap Probe ECUs while connected to scan 7E0, 7D1, 7C6, 7A0, 7D4, 7B3.")
                                .font(.system(size: 12))
                                .foregroundColor(CSTheme.textSecondary)
                        } else {
                            ForEach(vm.ecuProbeResults) { ecu in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(ecu.header) • \(ecu.ecuName)")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(.white)
                                        Text(ecu.summary)
                                            .font(.system(size: 11))
                                            .foregroundColor(CSTheme.textSecondary)
                                    }
                                    Spacer()
                                    Text(ecu.responded ? "ONLINE" : "OFFLINE")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(ecu.responded ? CSTheme.connectGreen : CSTheme.textSecondary)
                                }
                                .padding(8)
                                .background(Color.black.opacity(0.22))
                                .cornerRadius(6)
                            }
                        }
                    }
                    .padding(12)
                    .csCard()
                }
                .padding(12)
            }
        }
        .navigationTitle("ECU identifiers")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func infoRow(_ label: String, _ val: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 13))
                .foregroundColor(CSTheme.textSecondary)
            Spacer()
            Text(val)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundColor(.white)
                .multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - 11. My Garage

struct GarageView: View {
    @EnvironmentObject var vm: OBDViewModel

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "car.fill")
                                .font(.system(size: 26))
                                .foregroundColor(CSTheme.brandBlue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("2022 Hyundai i20 N Line")
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundColor(.white)
                                Text("1.0 T-GDI • BC3 / BI3 • iMT")
                                    .font(.system(size: 13))
                                    .foregroundColor(CSTheme.cyanAccent)
                            }
                            Spacer()
                        }
                        Divider().background(CSTheme.border)
                        HStack {
                            Text("Displacement")
                                .font(.system(size: 13))
                                .foregroundColor(CSTheme.textSecondary)
                            Spacer()
                            Text("998 cc (3-cyl Turbo)")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                        }
                        HStack {
                            Text("Loaded Custom PIDs")
                                .font(.system(size: 13))
                                .foregroundColor(CSTheme.textSecondary)
                            Spacer()
                            Text("\(vm.customPIDs.count) PIDs")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                        }
                    }
                    .padding(14)
                    .csCard()

                    if !vm.availablePacks.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("VEHICLE PID PACK")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(CSTheme.textSecondary)
                            ForEach(vm.availablePacks, id: \.self) { pack in
                                Button {
                                    vm.selectPack(pack)
                                } label: {
                                    HStack {
                                        Text(pack)
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundColor(.white)
                                        Spacer()
                                        if vm.selectedPack == pack {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundColor(CSTheme.connectGreen)
                                        }
                                    }
                                    .padding(10)
                                    .background(Color.black.opacity(0.25))
                                    .cornerRadius(8)
                                }
                            }
                        }
                        .padding(12)
                        .csCard()
                    }
                }
                .padding(12)
            }
        }
        .navigationTitle("My Garage")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 12. Terminal

struct TerminalView: View {
    @EnvironmentObject var vm: OBDViewModel
    @State private var terminalInput = ""
    private let quickCmds = ["ATI", "ATRV", "ATDP", "0100", "010C", "0902"]

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            VStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(quickCmds, id: \.self) { cmd in
                            Button(cmd) {
                                vm.sendTerminalCommand(cmd)
                            }
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(CSTheme.surfaceElevated)
                            .cornerRadius(6)
                            .disabled(!vm.isConnected)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                }

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        if vm.terminalLog.isEmpty {
                            Text("ELM327 / UDS Terminal ready. Connect adapter and send AT or OBD commands.")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(CSTheme.textSecondary)
                                .padding()
                        } else {
                            ForEach(Array(vm.terminalLog.enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundColor(line.hasPrefix(">") ? CSTheme.cyanAccent : .green)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .padding(10)
                }
                .background(Color.black.opacity(0.65))
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(CSTheme.border, lineWidth: 1))
                .padding(.horizontal, 12)

                HStack(spacing: 8) {
                    TextField("ATZ / 010C / 22E001", text: $terminalInput)
                        .font(.system(size: 14, design: .monospaced))
                        .padding(10)
                        .background(CSTheme.surface)
                        .cornerRadius(8)
                        .foregroundColor(.white)
                        .autocapitalization(.allCharacters)
                        .disableAutocorrection(true)

                    Button("Send") {
                        vm.sendTerminalCommand(terminalInput)
                        terminalInput = ""
                    }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 72, height: 42)
                    .background(vm.isConnected ? CSTheme.brandBlue : CSTheme.surfaceElevated)
                    .cornerRadius(8)
                    .disabled(!vm.isConnected)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }
        }
        .navigationTitle("Terminal")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 13. MCP Bridge

struct MCPBridgeView: View {
    @EnvironmentObject var vm: OBDViewModel

    var body: some View {
        ZStack {
            CSTheme.background.ignoresSafeArea()
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Enable Local Wi-Fi MCP Server", isOn: Binding(
                        get: { vm.mcpEnabled },
                        set: { vm.toggleMCPServer($0) }
                    ))
                    .foregroundColor(.white)

                    HStack {
                        Text("Endpoint")
                            .font(.system(size: 13))
                            .foregroundColor(CSTheme.textSecondary)
                        Spacer()
                        Text(vm.mcpEndpointText)
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundColor(vm.mcpEnabled ? CSTheme.connectGreen : CSTheme.textSecondary)
                    }
                }
                .padding(14)
                .csCard()

                VStack(alignment: .leading, spacing: 6) {
                    Text("HOW TO USE")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(CSTheme.textSecondary)
                    Text("Connect your iPhone and Mac/PC to the same Wi-Fi, enable the server above, and point the stdio bridge to the displayed http://<ip>:8765/mcp URL.")
                        .font(.system(size: 13))
                        .foregroundColor(CSTheme.textSecondary)
                }
                .padding(14)
                .csCard()

                Spacer()
            }
            .padding(12)
        }
        .navigationTitle("MCP Bridge")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct CSShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
