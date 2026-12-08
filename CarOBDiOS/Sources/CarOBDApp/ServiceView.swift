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
        ZStack {
            CSTheme.background.ignoresSafeArea()
            VStack(spacing: 10) {
                Picker("Mode", selection: $mode) {
                    Text("Coding & Service (\(vm.serviceRoutines.count))").tag(0)
                    Text("Actuators (\(vm.actuators.count))").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.top, 8)

                HStack(spacing: 8) {
                    TextField("Filter routines, actuators, or ECU...", text: $searchText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(CSTheme.surface)
                        .cornerRadius(8)
                        .foregroundColor(.white)

                    if mode == 0 {
                        Picker("Category", selection: $selectedCategory) {
                            ForEach(categories, id: \.self) { cat in
                                Text(cat).tag(cat)
                            }
                        }
                        .pickerStyle(.menu)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(CSTheme.surface)
                        .cornerRadius(8)
                    }
                }
                .padding(.horizontal, 12)

                if vm.settings.safeReadOnlyMode {
                    HStack(spacing: 8) {
                        Image(systemName: "lock.shield.fill")
                            .foregroundColor(CSTheme.connectGreen)
                        Text("Safe Read-Only Mode is active. Read state works; writes require unlocking in Settings -> Safety Guard.")
                            .font(.system(size: 11))
                            .foregroundColor(CSTheme.textSecondary)
                    }
                    .padding(10)
                    .csCard(cornerRadius: 8, borderColor: CSTheme.connectGreen.opacity(0.4))
                    .padding(.horizontal, 12)
                }

                ScrollView {
                    LazyVStack(spacing: 8) {
                        if !vm.lastServiceResult.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("LAST RESULT")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(CSTheme.brandBlue)
                                Text(vm.lastServiceResult)
                                    .font(.system(size: 13))
                                    .foregroundColor(.white)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .csCard()
                        }

                        if mode == 0 {
                            ForEach(filteredRoutines) { routine in
                                NavigationLink(destination: ServiceRoutineDetailView(routine: routine)) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(routine.name)
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundColor(.white)
                                                .multilineTextAlignment(.leading)
                                            HStack(spacing: 6) {
                                                Text(routine.category)
                                                    .font(.system(size: 11, weight: .medium))
                                                    .foregroundColor(CSTheme.brandBlue)
                                                Text("•")
                                                    .font(.system(size: 11))
                                                    .foregroundColor(CSTheme.textSecondary)
                                                Text("ECU \(routine.requestHeader)")
                                                    .font(.system(size: 11, design: .monospaced))
                                                    .foregroundColor(CSTheme.textSecondary)
                                            }
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(CSTheme.textSecondary)
                                    }
                                    .padding(12)
                                    .csCard(cornerRadius: 8)
                                }
                            }
                        } else {
                            ForEach(filteredActuators) { act in
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(act.name)
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundColor(.white)
                                        Text("\(act.requestHeader) • \(act.startCommand)")
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundColor(CSTheme.textSecondary)
                                    }
                                    Spacer()
                                    Button("Start") {
                                        pendingActuator = act
                                        pendingActuatorStart = true
                                        showActuatorConfirm = true
                                    }
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(vm.isConnected ? CSTheme.brandBlue : CSTheme.surfaceElevated)
                                    .cornerRadius(6)
                                    .disabled(!vm.isConnected || vm.isExecutingService)

                                    Button("Stop") {
                                        pendingActuator = act
                                        pendingActuatorStart = false
                                        showActuatorConfirm = true
                                    }
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(vm.isConnected ? CSTheme.disconnectRed : CSTheme.surfaceElevated)
                                    .cornerRadius(6)
                                    .disabled(!vm.isConnected || vm.isExecutingService)
                                }
                                .padding(12)
                                .csCard(cornerRadius: 8)
                            }
                        }

                        if !vm.serviceLog.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("UDS TRACE LOG")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(CSTheme.textSecondary)
                                ForEach(Array(vm.serviceLog.suffix(40).enumerated()), id: \.offset) { _, entry in
                                    Text(entry)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(.green)
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .csCard()
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 16)
                }
            }
        }
        .navigationTitle("Coding & Service")
        .navigationBarTitleDisplayMode(.inline)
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
        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(routine.name)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                        detailRow("ECU Header", "\(routine.requestHeader) (\(CAN11bitHelper.ecuName(forHeader: routine.requestHeader)))")
                        if !routine.openSession.isEmpty {
                            detailRow("Session", routine.openSession)
                        }
                        if !routine.preWrite.isEmpty {
                            detailRow("Security Access", routine.preWrite)
                        }
                        if !routine.description.isEmpty {
                            Text(routine.description)
                                .font(.system(size: 12))
                                .foregroundColor(CSTheme.warningAmber)
                        }
                        if !routine.notes.isEmpty {
                            Text(routine.notes)
                                .font(.system(size: 12))
                                .foregroundColor(CSTheme.textSecondary)
                        }
                    }
                    .padding(12)
                    .csCard()

                    if routine.hasCurrentState && !routine.readCommand.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("CURRENT ECU VALUE")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(CSTheme.textSecondary)
                            if !currentHex.isEmpty {
                                detailRow("Raw Hex", currentHex)
                            }
                            if let decoded = currentDecoded {
                                detailRow("Decoded", decoded)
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
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(vm.isConnected ? CSTheme.brandBlue : CSTheme.surfaceElevated)
                                .cornerRadius(8)
                            }
                            .disabled(!vm.isConnected || isReadingState)
                        }
                        .padding(12)
                        .csCard()
                    }

                    if !routine.options.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("ACTIONS")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(CSTheme.textSecondary)
                            ForEach(routine.options) { opt in
                                Button {
                                    pendingOption = opt
                                    showConfirm = true
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(opt.title)
                                                .font(.system(size: 14, weight: .medium))
                                                .foregroundColor(.white)
                                            if !opt.valueHex.isEmpty {
                                                Text("\(routine.writePrefix)\(opt.valueHex)")
                                                    .font(.system(size: 11, design: .monospaced))
                                                    .foregroundColor(CSTheme.textSecondary)
                                            }
                                        }
                                        Spacer()
                                        Image(systemName: "play.circle.fill")
                                            .font(.system(size: 20))
                                            .foregroundColor(CSTheme.brandBlue)
                                    }
                                    .padding(10)
                                    .background(Color.black.opacity(0.25))
                                    .cornerRadius(8)
                                }
                                .disabled(!vm.isConnected || vm.isExecutingService)
                            }
                        }
                        .padding(12)
                        .csCard()
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("CUSTOM PARAMETER INPUT")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(CSTheme.textSecondary)
                            TextField(routine.valueType == 1 ? "Numeric value" : "Hex payload", text: $customHex)
                                .padding(10)
                                .background(Color.black.opacity(0.35))
                                .cornerRadius(8)
                                .foregroundColor(.white)
                            Button("Write \(routine.writePrefix)") {
                                pendingOption = nil
                                showConfirm = true
                            }
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background((vm.isConnected && !customHex.isEmpty) ? CSTheme.disconnectRed : CSTheme.surfaceElevated)
                            .cornerRadius(8)
                            .disabled(!vm.isConnected || customHex.isEmpty || vm.isExecutingService)
                        }
                        .padding(12)
                        .csCard()
                    }
                }
                .padding(12)
            }
        }
        .navigationTitle(routine.category)
        .navigationBarTitleDisplayMode(.inline)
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

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12))
                .foregroundColor(CSTheme.textSecondary)
            Spacer()
            Text(value)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundColor(.white)
        }
    }

    private func formattedNumericOrHexInput() -> String {
        if routine.valueType == 1, let num = Int(customHex.trimmingCharacters(in: .whitespaces)) {
            let len = max(1, min(4, routine.dl))
            return String(format: "%0\(len * 2)X", num)
        }
        return customHex.replacingOccurrences(of: " ", with: "").uppercased()
    }
}
