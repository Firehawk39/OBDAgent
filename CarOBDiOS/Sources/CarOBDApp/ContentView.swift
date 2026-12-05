import SwiftUI
import CarOBDCore

struct ContentView: View {
    @EnvironmentObject var vm: OBDViewModel
    @State private var wifiHost = "192.168.0.10"
    @State private var wifiPort = "35000"
    @State private var terminalInput = ""
    @State private var pidSearch = ""
    @State private var ecuFilter = "All"
    @State private var diagSection = 0

    var body: some View {
        TabView {
            connectTab
                .tabItem { Label("Connect", systemImage: "antenna.radiowaves.left.and.right") }

            DashboardView()
                .tabItem { Label("Dashboard", systemImage: "gauge") }

            customPidsTab
                .tabItem { Label("i20 BC3", systemImage: "car.fill") }

            dtcTab
                .tabItem { Label("Diagnostics", systemImage: "exclamationmark.triangle") }

            ServiceView()
                .tabItem { Label("Service", systemImage: "wrench.and.screwdriver") }
        }
    }

    private var connectTab: some View {
        NavigationView {
            Form {
                Section("Status") {
                    Text(vm.statusText).font(.subheadline)
                    Text("VIN: \(vm.vin)").font(.caption).foregroundColor(.secondary)
                    NavigationLink("Settings, Units, 0–100 Timer & Backups") {
                        SettingsAndToolsView()
                    }
                }
                Section("Adapters") {
                    Button("Connect BLE ELM327") { vm.connectBLE() }
                    HStack {
                        TextField("Host", text: $wifiHost)
                        TextField("Port", text: $wifiPort)
                            .frame(width: 64)
                    }
                    Button("Connect Wi-Fi ELM327") {
                        vm.connectWiFi(host: wifiHost, port: UInt16(wifiPort) ?? 35000)
                    }
                    Button("Connect Offline Mock") { vm.connectMock() }
                    if vm.isConnected {
                        Button("Disconnect", role: .destructive) { vm.disconnect() }
                    }
                }
                Section("Agent MCP Bridge") {
                    Toggle("Enable Local MCP Server", isOn: Binding(
                        get: { vm.mcpEnabled },
                        set: { vm.toggleMCPServer($0) }
                    ))
                    Text(vm.mcpEndpointText)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("CarOBD")
        }
        .navigationViewStyle(.stack)
    }

    private var pidsTab: some View {
        NavigationView {
            List {
                Button("Start / Stop Live Polling") { vm.togglePolling() }
                ForEach(PIDRegistry.standardPIDs) { pid in
                    HStack {
                        Text(pid.name).font(.subheadline).lineLimit(1)
                        Spacer()
                        if let v = vm.liveValues[pid.id] {
                            Text(String(format: "%.1f %@", v, pid.unit))
                                .font(.subheadline)
                                .monospacedDigit()
                        } else {
                            Text("--").foregroundColor(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Live Data")
        }
        .navigationViewStyle(.stack)
    }

    private var customPidsTab: some View {
        let ecuCategories = ["All"] + Array(Set(vm.customPIDs.map(\.ecuCategory))).sorted()
        let filtered = vm.customPIDs.filter { pid in
            (ecuFilter == "All" || pid.ecuCategory == ecuFilter) &&
            (pidSearch.isEmpty ||
             pid.name.localizedCaseInsensitiveContains(pidSearch) ||
             pid.command.localizedCaseInsensitiveContains(pidSearch))
        }

        return NavigationView {
            List {
                Section {
                    if !vm.availablePacks.isEmpty {
                        Picker("Vehicle Pack", selection: Binding(
                            get: { vm.selectedPack },
                            set: { vm.selectPack($0) }
                        )) {
                            ForEach(vm.availablePacks, id: \.self) { pack in
                                Text(pack).tag(pack)
                            }
                        }
                    }

                    Picker("ECU Filter", selection: $ecuFilter) {
                        ForEach(ecuCategories, id: \.self) { cat in
                            Text(cat).tag(cat)
                        }
                    }
                    .pickerStyle(.menu)

                    HStack {
                        Button(vm.isPollingCustom ? "Stop Multi-ECU Poll" : "Poll All (\(filtered.count))") {
                            vm.toggleCustomPolling(ecuFilter: ecuFilter)
                        }
                        .disabled(!vm.isConnected)
                        Spacer()
                        Button("Refresh Once") {
                            vm.pollAllCustomPIDsOnce(ecuFilter: ecuFilter)
                        }
                        .disabled(!vm.isConnected)
                    }
                }

                Section("\(ecuFilter) Telemetry (\(filtered.count) PIDs)") {
                    ForEach(filtered) { pid in
                        Button {
                            vm.queryCustomPID(pid)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pid.shortName ?? pid.name)
                                        .font(.subheadline)
                                        .foregroundColor(.primary)
                                    Text("\(pid.effectiveHeader) • \(pid.command) • SBI:\(pid.sbi ?? 0)")
                                        .font(.system(.caption2, design: .monospaced))
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                if let v = vm.customValues[pid.id] {
                                    Text(formatCustomPIDValue(v, pid: pid))
                                        .font(.subheadline)
                                        .monospacedDigit()
                                } else {
                                    Text("Tap").font(.caption).foregroundColor(.accentColor)
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $pidSearch, prompt: "Filter i20 PIDs or UDS commands")
            .navigationTitle("i20 BC3 Multi-ECU")
        }
        .navigationViewStyle(.stack)
    }

    private func formatCustomPIDValue(_ value: Double, pid: CustomPIDDefinition) -> String {
        if pid.name.contains("Gear") && !pid.name.contains("Ratio") {
            let gear = Int(value.rounded())
            switch gear {
            case -1: return "R (-1)"
            case 0: return "N / P (0)"
            default: return "G\(gear)"
            }
        }
        return vm.formattedValue(value, unitCode: pid.units).text
    }

    private var dtcTab: some View {
        NavigationView {
            VStack(spacing: 0) {
                Picker("Section", selection: $diagSection) {
                    Text("DTCs").tag(0)
                    Text("Freeze").tag(1)
                    Text("Mode 06").tag(2)
                    Text("Readiness").tag(3)
                    Text("AT").tag(4)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                if diagSection == 0 {
                    List {
                        HStack {
                            Button("Scan All ECUs") { vm.readDTCs() }
                                .disabled(!vm.isConnected)
                            Spacer()
                            Button("Clear All DTCs", role: .destructive) { vm.clearDTCs() }
                                .disabled(!vm.isConnected)
                        }
                        if vm.ecuDTCs.isEmpty && vm.dtcs.isEmpty {
                            Text("No trouble codes scanned yet.")
                                .foregroundColor(.secondary)
                        } else if !vm.ecuDTCs.isEmpty {
                            ForEach(vm.ecuDTCs) { ecu in
                                Section("\(ecu.header) • \(ecu.ecuName)") {
                                    if ecu.dtcs.isEmpty {
                                        Text("No faults stored")
                                            .font(.caption)
                                            .foregroundColor(.green)
                                    } else {
                                        ForEach(ecu.dtcs) { dtc in
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(dtc.code).font(.headline)
                                                Text(dtc.description)
                                                    .font(.caption)
                                                    .foregroundColor(.secondary)
                                            }
                                        }
                                    }
                                }
                            }
                        } else {
                            ForEach(vm.dtcs) { dtc in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(dtc.code).font(.headline)
                                    Text(dtc.description)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                } else if diagSection == 1 {
                    List {
                        Button("Read Mode 02 Freeze Frame") { vm.readFreezeFrame() }
                            .disabled(!vm.isConnected)
                        if vm.freezeFrameValues.isEmpty {
                            Text("No freeze frame snapshot loaded.")
                                .foregroundColor(.secondary)
                        } else {
                            ForEach(vm.freezeFrameValues, id: \.pid.id) { item in
                                HStack {
                                    Text(item.pid.name)
                                    Spacer()
                                    Text(String(format: "%.2f %@", item.value, item.pid.unit))
                                        .monospacedDigit()
                                }
                            }
                        }
                    }
                } else if diagSection == 2 {
                    List {
                        Button("Read Mode 06 Monitors") { vm.readMode06() }
                            .disabled(!vm.isConnected)
                        if vm.mode06Tests.isEmpty {
                            Text("No Mode 06 monitor results loaded.")
                                .foregroundColor(.secondary)
                        } else {
                            ForEach(vm.mode06Tests) { item in
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(item.label).font(.subheadline)
                                        Text(String(format: "Val %.0f (Min %.0f - Max %.0f)", item.rawValue, item.minLimit, item.maxLimit))
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Text(item.passed ? "PASS" : "FAIL")
                                        .font(.caption.bold())
                                        .foregroundColor(item.passed ? .green : .red)
                                }
                            }
                        }
                    }
                } else if diagSection == 3 {
                    List {
                        Section("Emission Readiness (Mode 01 PID 01)") {
                            Button("Read Readiness Monitors") { vm.readReadiness() }
                                .disabled(!vm.isConnected)
                            if let report = vm.readinessReport {
                                HStack {
                                    Text("MIL (Check Engine)")
                                    Spacer()
                                    Text(report.milOn ? "ON (\(report.dtcCount) DTCs)" : "OFF (\(report.dtcCount) DTCs)")
                                        .font(.caption.bold())
                                        .foregroundColor(report.milOn ? .red : .green)
                                }
                                HStack {
                                    Text("Ignition Type")
                                    Spacer()
                                    Text(report.isCompressionIgnition ? "Compression (Diesel)" : "Spark (Petrol)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                ForEach(report.monitors) { mon in
                                    HStack {
                                        Text(mon.name).font(.subheadline)
                                        Spacer()
                                        if !mon.supported {
                                            Text("N/A").font(.caption).foregroundColor(.secondary)
                                        } else {
                                            Text(mon.ready ? "READY" : "NOT READY")
                                                .font(.caption.bold())
                                                .foregroundColor(mon.ready ? .green : .orange)
                                        }
                                    }
                                }
                            } else {
                                Text("Tap Read Readiness Monitors to inspect emission status.")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }

                        Section("Vehicle Information (Mode 09)") {
                            Button("Read Mode 09 Info") { vm.readMode09() }
                                .disabled(!vm.isConnected)
                            if let info = vm.mode09Info {
                                HStack {
                                    Text("VIN")
                                    Spacer()
                                    Text(info.vin).font(.system(.caption, design: .monospaced))
                                }
                                if !info.calibrationIDs.isEmpty {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Calibration ID").font(.caption).foregroundColor(.secondary)
                                        Text(info.calibrationIDs.joined(separator: ", "))
                                            .font(.system(.caption, design: .monospaced))
                                    }
                                }
                                if !info.ecuNames.isEmpty {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("ECU Name").font(.caption).foregroundColor(.secondary)
                                        Text(info.ecuNames.joined(separator: ", "))
                                            .font(.system(.caption, design: .monospaced))
                                    }
                                }
                            }
                        }
                    }
                } else {
                    terminalBody
                }
            }
            .navigationTitle("Diagnostics")
        }
        .navigationViewStyle(.stack)
    }

    private var terminalBody: some View {
        VStack {
            List(vm.terminalLog, id: \.self) { line in
                Text(line).font(.system(.caption, design: .monospaced))
            }
            HStack {
                TextField("ATZ / 010C / 2201A4", text: $terminalInput)
                    .textFieldStyle(.roundedBorder)
                Button("Send") {
                    vm.sendTerminalCommand(terminalInput)
                    terminalInput = ""
                }
                .disabled(!vm.isConnected)
            }
            .padding()
        }
    }
}
