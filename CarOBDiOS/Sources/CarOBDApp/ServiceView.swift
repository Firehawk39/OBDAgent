import SwiftUI
import CarOBDCore

struct ServiceView: View {
    @EnvironmentObject var vm: OBDViewModel
    @State private var mode = 0
    @State private var selectedCategory = "All"
    @State private var searchText = ""
    @State private var pendingActuator: HyundaiKiaActuator?
    @State private var pendingActuatorStart = true
    @State private var showActuatorConfirm = false

    private var categories: [String] {
        let unique = Array(Set(vm.serviceRoutines.map(\.category))).sorted()
        return ["All"] + unique
    }

    private var filteredRoutines: [ServiceRoutine] {
        vm.serviceRoutines.filter { r in
            (selectedCategory == "All" || r.category == selectedCategory) &&
            (searchText.isEmpty ||
             r.name.localizedCaseInsensitiveContains(searchText) ||
             r.category.localizedCaseInsensitiveContains(searchText) ||
             r.requestHeader.localizedCaseInsensitiveContains(searchText))
        }
    }

    private var filteredActuators: [HyundaiKiaActuator] {
        vm.actuators.filter { a in
            searchText.isEmpty ||
            a.name.localizedCaseInsensitiveContains(searchText) ||
            a.group.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                Picker("Mode", selection: $mode) {
                    Text("Service & Coding").tag(0)
                    Text("Actuators (\(vm.actuators.count))").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                List {
                    if !vm.lastServiceResult.isEmpty {
                        Section("Last Result") {
                            Text(vm.lastServiceResult)
                                .font(.subheadline)
                                .foregroundColor(.primary)
                        }
                    }

                    if mode == 0 {
                        Section {
                            Picker("Category", selection: $selectedCategory) {
                                ForEach(categories, id: \.self) { cat in
                                    Text(cat).tag(cat)
                                }
                            }
                        }

                        Section("Hyundai / Kia Service & Coding (\(filteredRoutines.count))") {
                            ForEach(filteredRoutines) { routine in
                                NavigationLink {
                                    ServiceRoutineDetailView(routine: routine)
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(routine.name)
                                            .font(.subheadline.weight(.medium))
                                        HStack(spacing: 6) {
                                            Text(routine.category)
                                                .font(.caption2)
                                                .foregroundColor(.accentColor)
                                            Text("•")
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                            Text("ECU \(routine.requestHeader)")
                                                .font(.system(.caption2, design: .monospaced))
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                        }
                    } else {
                        Section("Hyundai / Kia Actuator Tests (\(filteredActuators.count))") {
                            ForEach(filteredActuators) { act in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(act.name).font(.subheadline)
                                        Text("\(act.requestHeader) • \(act.startCommand)")
                                            .font(.system(.caption2, design: .monospaced))
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Button("Start") {
                                        pendingActuator = act
                                        pendingActuatorStart = true
                                        showActuatorConfirm = true
                                    }
                                    .buttonStyle(.bordered)
                                    .disabled(!vm.isConnected || vm.isExecutingService)

                                    Button("Stop") {
                                        pendingActuator = act
                                        pendingActuatorStart = false
                                        showActuatorConfirm = true
                                    }
                                    .buttonStyle(.bordered)
                                    .disabled(!vm.isConnected || vm.isExecutingService)
                                }
                            }
                        }
                    }

                    if !vm.serviceLog.isEmpty {
                        Section("UDS Trace Log") {
                            ForEach(Array(vm.serviceLog.suffix(40).enumerated()), id: \.offset) { _, entry in
                                Text(entry)
                                    .font(.system(.caption2, design: .monospaced))
                            }
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Filter routines, actuators, or ECU")
            .navigationTitle("Service & Actuators")
            .alert("Confirm Actuator Test", isPresented: $showActuatorConfirm) {
                Button(pendingActuatorStart ? "Start" : "Stop", role: .destructive) {
                    if let act = pendingActuator {
                        vm.executeActuator(act, start: pendingActuatorStart)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if let act = pendingActuator {
                    Text("\(pendingActuatorStart ? "Activate" : "Deactivate") \(act.name) on ECU \(act.requestHeader)?")
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}

private struct ServiceRoutineDetailView: View {
    @EnvironmentObject var vm: OBDViewModel
    let routine: ServiceRoutine

    @State private var currentHex = ""
    @State private var currentDecoded: String?
    @State private var customHex = ""
    @State private var pendingOption: ServiceOption?
    @State private var showConfirm = false
    @State private var isReadingState = false

    var body: some View {
        Form {
            Section("Overview") {
                Text(routine.name).font(.headline)
                HStack {
                    Text("ECU Header").foregroundColor(.secondary)
                    Spacer()
                    Text("\(routine.requestHeader) (\(CAN11bitHelper.ecuName(forHeader: routine.requestHeader)))")
                }
                if !routine.openSession.isEmpty {
                    HStack {
                        Text("Session").foregroundColor(.secondary)
                        Spacer()
                        Text(routine.openSession).font(.system(.body, design: .monospaced))
                    }
                }
                if !routine.preWrite.isEmpty {
                    HStack {
                        Text("Security Access").foregroundColor(.secondary)
                        Spacer()
                        Text(routine.preWrite).font(.system(.body, design: .monospaced))
                    }
                }
                if !routine.description.isEmpty {
                    Text(routine.description)
                        .font(.caption)
                        .foregroundColor(.orange)
                }
                if !routine.notes.isEmpty {
                    Text(routine.notes)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            if routine.hasCurrentState && !routine.readCommand.isEmpty {
                Section("Current ECU Value") {
                    if !currentHex.isEmpty {
                        HStack {
                            Text("Raw Hex").foregroundColor(.secondary)
                            Spacer()
                            Text(currentHex).font(.system(.caption, design: .monospaced))
                        }
                    }
                    if let decoded = currentDecoded {
                        HStack {
                            Text("Decoded").foregroundColor(.secondary)
                            Spacer()
                            Text(decoded)
                        }
                    }
                    Button {
                        Task {
                            isReadingState = true
                            let state = await vm.readServiceState(routine)
                            currentHex = state.hex
                            currentDecoded = state.decodedLabel
                            isReadingState = false
                        }
                    } label: {
                        HStack {
                            Text("Read Current State (\(routine.readCommand))")
                            if isReadingState { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(!vm.isConnected || isReadingState)
                }
            }

            if !routine.options.isEmpty {
                Section("Actions") {
                    ForEach(routine.options) { opt in
                        Button {
                            pendingOption = opt
                            showConfirm = true
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(opt.title).foregroundColor(.primary)
                                    if !opt.valueHex.isEmpty {
                                        Text("\(routine.writePrefix)\(opt.valueHex)")
                                            .font(.system(.caption2, design: .monospaced))
                                            .foregroundColor(.secondary)
                                    }
                                }
                                Spacer()
                                Image(systemName: "play.circle.fill")
                                    .foregroundColor(.accentColor)
                            }
                        }
                        .disabled(!vm.isConnected || vm.isExecutingService)
                    }
                }
            } else {
                Section("Custom Parameter Input") {
                    TextField(routine.valueType == 1 ? "Numeric value" : "Hex payload", text: $customHex)
                        .textFieldStyle(.roundedBorder)
                    Button("Write \(routine.writePrefix)") {
                        pendingOption = nil
                        showConfirm = true
                    }
                    .disabled(!vm.isConnected || customHex.isEmpty || vm.isExecutingService)
                }
            }
        }
        .navigationTitle(routine.category)
        .alert("Confirm ECU Operation", isPresented: $showConfirm) {
            Button("Execute", role: .destructive) {
                let hexArg = routine.options.isEmpty ? formattedNumericOrHexInput() : nil
                vm.executeServiceRoutine(routine, option: pendingOption, customHex: hexArg)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            let targetLabel = pendingOption?.title ?? customHex
            Text("Send command to ECU \(routine.requestHeader) for \"\(routine.name)\" (\(targetLabel))? Ensure vehicle prerequisites are met.")
        }
    }

    private func formattedNumericOrHexInput() -> String {
        if routine.valueType == 1, let num = Int(customHex.trimmingCharacters(in: .whitespaces)) {
            let len = max(1, min(4, routine.dl))
            let hex = String(format: "%0\(len * 2)X", num)
            return hex
        }
        return customHex.replacingOccurrences(of: " ", with: "").uppercased()
    }
}
