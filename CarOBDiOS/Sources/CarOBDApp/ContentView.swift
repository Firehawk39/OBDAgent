import SwiftUI
import CarOBDCore

enum AppTab: String, CaseIterable {
    case live = "Live"
    case trip = "Trip"
    case fuel = "Fuel"
    case care = "Care"
    case vehicle = "Vehicle"

    var icon: String {
        switch self {
        case .live: return "gauge"
        case .trip: return "map.fill"
        case .fuel: return "fuelpump.fill"
        case .care: return "wrench.and.screwdriver.fill"
        case .vehicle: return "car.fill"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var vm: OBDViewModel
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var activeTab: AppTab = .live
    /// Direction of the most recent tab change; drives the asymmetric slide transition.
    @State private var tabTransitionForward = true
    @State private var selectedLivePage: Int = 0
    @State private var hideLandscapeChrome = false
    @State private var showConnectionSheet = false

    private let livePageTitles = ["Cockpit", "Track", "Charts"]
    private var isLandscape: Bool { verticalSizeClass == .compact }

    var body: some View {
        bodyContent()
    }

    /// Plain function (not `@ViewBuilder`) so body evaluations can be counted
    /// for the Performance HUD without violating SwiftUI's result builder.
    private func bodyContent() -> some View {
        let _ = PerformanceMonitor.shared.onRootBody()
        return GeometryReader { geo in
            let isWide = isLandscape || geo.size.width > geo.size.height
            let isPad = geo.size.width >= 900

            ZStack {
                CSTheme.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    if !isWide || !hideLandscapeChrome {
                        veloraTopHeader(isWide: isWide, isPad: isPad)
                            .transition(
                                isWide
                                    ? .asymmetric(
                                        insertion: .move(edge: .top).combined(with: .opacity),
                                        removal: .move(edge: .top).combined(with: .opacity)
                                    )
                                    : .identity
                            )
                    }

                    Group {
                        switch activeTab {
                        case .live:
                            DashboardView(
                                live: vm.liveStore,
                                selectedPage: $selectedLivePage,
                                onToggleFullscreen: {
                                    if isWide {
                                        withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) {
                                            hideLandscapeChrome.toggle()
                                        }
                                    }
                                }
                            )
                        case .trip:
                            NavigationView {
                                TripsTabView()
                                    .navigationBarHidden(isWide)
                            }
                            .navigationViewStyle(.stack)
                        case .fuel:
                            NavigationView {
                                FuelTabView()
                                    .navigationBarHidden(isWide)
                            }
                            .navigationViewStyle(.stack)
                        case .care:
                            NavigationView {
                                CareTabView()
                                    .navigationBarHidden(isWide)
                            }
                            .navigationViewStyle(.stack)
                        case .vehicle:
                            NavigationView {
                                VehicleTabView(showConnectionSheet: $showConnectionSheet)
                                    .navigationBarHidden(isWide)
                            }
                            .navigationViewStyle(.stack)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(activeTab)
                    .transition(.asymmetric(
                        insertion: .move(edge: tabTransitionForward ? .trailing : .leading),
                        removal: .move(edge: tabTransitionForward ? .leading : .trailing)
                    ))
                    .animation(.easeInOut(duration: 0.22), value: activeTab)
                    .simultaneousGesture(unifiedTabSwipeGesture)

                    if !isWide {
                        portraitBottomBar
                    }
                }
            }
            .font(CSTheme.textFont(size: 14))
            .accentColor((AccentColorPreset(rawValue: vm.accentIndex) ?? .performanceRed).color)
            .environment(\.carobdThemeStamp, vm.accentIndex + (vm.useLightTheme ? 100 : 0))
            .preferredColorScheme(vm.useLightTheme ? .light : .dark)
            .statusBar(hidden: isWide)
            .onAppear {
                syncLayout(geo: geo, isWide: isWide)
            }
            .onChange(of: geo.size) { _ in
                syncLayout(geo: geo, isWide: isWide)
            }
            .onChange(of: activeTab) { _ in
                syncLayout(geo: geo, isWide: isWide)
            }
        }
        .overlay(alignment: .top) { relinkBanner }
        .sheet(isPresented: $showConnectionSheet) {
            AdapterQuickSheet()
                .preferredColorScheme(vm.useLightTheme ? .light : .dark)
                .environment(\.carobdThemeStamp, vm.accentIndex + (vm.useLightTheme ? 100 : 0))
        }
        .onAppear {
            vm.requestInitialPermissionsIfNeeded()
            if vm.settings.autoConnectLastDevice && !vm.isConnected && !vm.isConnecting {
                vm.connectSelectedAdapter()
            }
        }
        .onChange(of: scenePhase) { phase in
            // Flush debounced fuel/distance accumulators before the app is
            // suspended so a jetsam kill cannot lose trip data.
            if phase != .active {
                vm.calculatedEngine.flushPersistence()
            }
        }
    }

    // MARK: - Re-linking / link-condition banner

    @ViewBuilder
    private var relinkBanner: some View {
        if vm.isRelinking {
            linkBanner(
                icon: "arrow.triangle.2.circlepath",
                spinning: true,
                title: "Re-linking adapter…",
                subtitle: [
                    "Attempt \(max(1, vm.relinkAttempts))" as String?,
                    vm.relinkReason.isEmpty ? nil : vm.relinkReason,
                    vm.relinkBackoffMs > 0 ? "retry in \(vm.relinkBackoffMs / 1000)s" : nil
                ].compactMap { $0 }.joined(separator: " · "),
                tint: CSTheme.amber,
                cancelAction: { vm.disconnect() }
            )
        } else if vm.linkFailureKind == .noVehicleData {
            linkBanner(
                icon: "car.slash",
                spinning: false,
                title: "Adapter OK — no vehicle data",
                subtitle: "Check ignition and OBD-II connection; no reconnect will be forced.",
                tint: CSTheme.amber,
                cancelAction: nil
            )
        }
    }

    private func linkBanner(icon: String, spinning: Bool, title: String, subtitle: String,
                            tint: Color, cancelAction: (() -> Void)?) -> some View {
        HStack(spacing: 10) {
            if spinning {
                ProgressView()
                    .scaleEffect(0.7)
            } else {
                Image(systemName: icon)
                    .foregroundColor(tint)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(CSTheme.textFont(size: 13, weight: .bold))
                    .foregroundColor(CSTheme.textPrimary)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(CSTheme.textFont(size: 11))
                        .foregroundColor(CSTheme.textSecondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 4)
            if let cancelAction {
                Button("Cancel") { cancelAction() }
                    .font(CSTheme.textFont(size: 12, weight: .bold))
                    .foregroundColor(CSTheme.textSecondary)
            }
        }
        .padding(10)
        .background(CSTheme.surfaceElevated.opacity(0.96))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(tint.opacity(0.5), lineWidth: 1))
        .padding(8)
    }

    private func syncLayout(geo: GeometryProxy, isWide: Bool) {
        let sizeClassName = verticalSizeClass == .compact ? "compact" : (verticalSizeClass == .regular ? "regular" : "unknown")
        vm.updateUILayout(
            width: geo.size.width,
            height: geo.size.height,
            safeTop: geo.safeAreaInsets.top,
            safeBottom: geo.safeAreaInsets.bottom,
            safeLeading: geo.safeAreaInsets.leading,
            safeTrailing: geo.safeAreaInsets.trailing,
            isWide: isWide,
            verticalSizeClass: sizeClassName,
            activeTab: activeTab.rawValue
        )
    }

    // MARK: - Velora-Style Floating Top Header (Landscape Nav Pill + Status)

    @ViewBuilder
    private func veloraTopHeader(isWide: Bool, isPad: Bool) -> some View {
        let btnSize: CGFloat = isPad ? 40 : 32

        // Wide/landscape pill sized from Velora's landscape pill only.
        // H-pad is trimmed by the width of the extra (5th) OBD tab so the
        // overall pill matches Velora's wide dimensions.
        let pillFont: CGFloat = isPad ? 16 : 14
        let pillHPad: CGFloat = isPad ? 15 : 16
        let pillVPad: CGFloat = 8
        let pillPad: CGFloat = 10
        let pillScale: CGFloat = isWide ? 1.05 : 1.10

        // Wide only: keep left/right chrome at the same ratio they had
        // against the old wide icon pill. Portrait stays exactly as before.
        let chromeScale: CGFloat = isWide ? (isPad ? 1.18 : 1.40) : 1.0

        ZStack {
            HStack(spacing: isPad ? 14 : 10) {
                // Left: Discreet OBD status + wordmark
                Button {
                    showConnectionSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(vm.isConnected ? CSTheme.connectGreen : (vm.isConnecting ? CSTheme.amber : CSTheme.disconnectRed))
                            .frame(width: isPad ? 10 : 8, height: isPad ? 10 : 8)
                            .scaleEffect((vm.isConnecting || vm.isRelinking) ? 1.25 : 1.0)
                            .animation(
                                (vm.isConnecting || vm.isRelinking)
                                    ? .easeInOut(duration: 0.85).repeatForever(autoreverses: true)
                                    : .default,
                                value: vm.isConnecting || vm.isRelinking
                            )
                        Text(vm.isDemoMode && vm.isConnected ? "DEMO" : "OBDAgent")
                            .font(CSTheme.headFont(size: isPad ? 18 : (isWide ? 15 : 17), weight: .bold))
                            .foregroundColor(CSTheme.textPrimary)
                    }
                    .padding(.horizontal, isPad ? 14 : 10)
                    .padding(.vertical, isPad ? 8 : 6)
                    .background(CSTheme.surface)
                    .cornerRadius(20)
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(CSTheme.border, lineWidth: 1))
                }
                .scaleEffect(isWide ? chromeScale : 1.0, anchor: .leading)

                Spacer(minLength: 4)

                // Right: Live Mode Dropdown (only on Live tab) + Theme Circle
                HStack(spacing: isPad ? 10 : 8) {
                    if activeTab == .live {
                        Menu {
                            ForEach(0..<livePageTitles.count, id: \.self) { idx in
                                Button {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        selectedLivePage = idx
                                    }
                                } label: {
                                    Label(
                                        livePageTitles[idx],
                                        systemImage: livePageIcon(idx)
                                    )
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: livePageIcon(selectedLivePage))
                                    .font(CSTheme.textFont(size: isPad ? 16 : 14, weight: .semibold))
                                    .foregroundColor(CSTheme.textPrimary)
                                    .frame(width: isPad ? 20 : 18, height: isPad ? 20 : 18)
                                Image(systemName: "chevron.down")
                                    .font(CSTheme.textFont(size: isPad ? 10.5 : 9.5, weight: .semibold))
                                    .foregroundColor((AccentColorPreset(rawValue: vm.accentIndex) ?? .performanceRed).color)
                            }
                            .frame(width: isPad ? 56 : 48, height: btnSize)
                            .background(CSTheme.surface)
                            .cornerRadius(btnSize / 2)
                            .overlay(RoundedRectangle(cornerRadius: btnSize / 2).stroke(CSTheme.border, lineWidth: 1))
                        }
                    }

                    Button {
                        vm.setLightTheme(!vm.useLightTheme)
                    } label: {
                        Image(systemName: vm.useLightTheme ? "moon.fill" : "sun.max.fill")
                            .font(CSTheme.textFont(size: isPad ? 16 : 13.5, weight: .regular))
                            .foregroundColor(CSTheme.amber)
                            .frame(width: btnSize, height: btnSize)
                            .background(CSTheme.surface)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(CSTheme.border, lineWidth: 1))
                    }
                }
                .scaleEffect(isWide ? chromeScale : 1.0, anchor: .trailing)
                .animation(nil, value: activeTab)
            }

            // Center: dead-center letter pill in landscape, sized to match Velora
            if isWide {
                HStack(spacing: 0) {
                    ForEach(AppTab.allCases, id: \.self) { tab in
                        let selected = activeTab == tab
                        Button {
                            handleTabTap(tab)
                        } label: {
                            Text(tab.rawValue)
                                .font(CSTheme.textFont(size: pillFont, weight: selected ? .bold : .medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundColor(selected ? CSTheme.amber : CSTheme.textSecondary)
                                .padding(.horizontal, pillHPad)
                                .padding(.vertical, pillVPad)
                                .background(
                                    Capsule()
                                        .fill(selected ? CSTheme.surfaceElevated : Color.clear)
                                )
                        }
                        .accessibilityLabel(tab.rawValue)
                        .buttonStyle(ScalePressButtonStyle())
                    }
                }
                .padding(pillPad)
                .background(CSTheme.surface)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(CSTheme.border, lineWidth: 1))
                .scaleEffect(pillScale)
            }
        }
        .padding(.horizontal, isPad ? 20 : (isWide ? 14 : 12))
        .padding(.top, isPad ? 8 : (isWide ? 2 : 6))
        .padding(.bottom, isPad ? 14 : (isWide ? 10 : 12))
        .background(CSTheme.background)
    }

    // MARK: - Floating Bottom Tab Bar (iPhone Portrait — Image 3 Style)

    private var unifiedTabSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                handleHorizontalSwipe(
                    horizontal: value.translation.width,
                    vertical: value.translation.height,
                    startX: value.startLocation.x
                )
            }
    }

    private func handleHorizontalSwipe(horizontal: CGFloat, vertical: CGFloat, startX: CGFloat) {
        guard abs(horizontal) > 40, abs(horizontal) > abs(vertical) * 1.25 else { return }
        let advancingRight = horizontal < 0
        tabTransitionForward = advancingRight

        if activeTab == .live {
            if advancingRight && selectedLivePage == livePageTitles.count - 1 {
                withAnimation(.easeInOut(duration: 0.22)) {
                    activeTab = .trip
                }
            }
            return
        }

        // Preserve iOS interactive back-swipe from the far left edge inside NavigationView.
        if !advancingRight && startX < 28 { return }

        let tabs = AppTab.allCases
        guard let idx = tabs.firstIndex(of: activeTab) else { return }
        if advancingRight {
            guard idx + 1 < tabs.count else { return } // Stop at Vehicle (last tab)
            withAnimation(.easeInOut(duration: 0.22)) {
                activeTab = tabs[idx + 1]
            }
        } else {
            if idx > 1 {
                withAnimation(.easeInOut(duration: 0.22)) {
                    activeTab = tabs[idx - 1]
                }
            } else if idx == 1 {
                // Swipe right from Trip lands on the last Live page (Charts)
                withAnimation(.easeInOut(duration: 0.22)) {
                    selectedLivePage = livePageTitles.count - 1
                    activeTab = .live
                }
            }
        }
    }

    private func handleTabTap(_ tab: AppTab) {
        if tab == activeTab {
            if tab == .live {
                guard selectedLivePage != 0 else { return }
                withAnimation(.easeInOut(duration: 0.22)) {
                    selectedLivePage = 0
                }
            } else {
                popActiveNavigationToRoot()
            }
            return
        }
        let oldTabIndex = AppTab.allCases.firstIndex(of: activeTab) ?? 0
        let newTabIndex = AppTab.allCases.firstIndex(of: tab) ?? 0
        tabTransitionForward = newTabIndex >= oldTabIndex
        withAnimation(.easeInOut(duration: 0.22)) {
            activeTab = tab
        }
    }

    private func popActiveNavigationToRoot() {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows where window.isKeyWindow {
                guard let root = window.rootViewController else { continue }
                if let nav = findDeepestPushedNavigationController(from: root) {
                    nav.popToRootViewController(animated: true)
                }
            }
        }
    }

    private func findDeepestPushedNavigationController(from vc: UIViewController) -> UINavigationController? {
        if let presented = vc.presentedViewController,
           let nav = findDeepestPushedNavigationController(from: presented) {
            return nav
        }
        for child in vc.children.reversed() {
            if let nav = findDeepestPushedNavigationController(from: child) {
                return nav
            }
        }
        if let nav = vc as? UINavigationController, nav.viewControllers.count > 1 {
            return nav
        }
        return nil
    }

    private func livePageIcon(_ idx: Int) -> String {
        switch idx {
        case 0: return "speedometer"
        case 1: return "flag.fill"
        case 2: return "chart.xyaxis.line"
        default: return "speedometer"
        }
    }

    private var portraitBottomBar: some View {
        HStack(spacing: 4) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                let selected = activeTab == tab
                Button {
                    handleTabTap(tab)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon)
                            .font(CSTheme.textFont(size: 17, weight: selected ? .semibold : .regular))
                            .foregroundColor(selected ? CSTheme.amber : CSTheme.textSecondary)
                        Text(tab.rawValue)
                            .font(CSTheme.textFont(size: 10, weight: selected ? .semibold : .medium))
                            .foregroundColor(selected ? CSTheme.amber : CSTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 18)
                            .fill(selected ? CSTheme.surfaceElevated : Color.clear)
                    )
                }
                .buttonStyle(ScalePressButtonStyle())
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(CSTheme.surface.opacity(0.96))
        .cornerRadius(24)
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(CSTheme.border, lineWidth: 1))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }
}

// MARK: - Quick Bluetooth Adapter Sheet (Bluetooth-Only)

struct AdapterQuickSheet: View {
    @EnvironmentObject var vm: OBDViewModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var scanner = BLEDiscoveryScanner()
    @State private var includeAll = false

    var body: some View {
        NavigationView {
            ZStack {
                CSTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 12) {
                        // Current Connection / Quick Connect Card
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(vm.isConnected ? CSTheme.connectGreen : (vm.isConnecting ? CSTheme.amber : CSTheme.disconnectRed))
                                    .frame(width: 10, height: 10)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(vm.isConnected ? "Connected" : (vm.isConnecting ? "Connecting..." : "Bluetooth OBD-II"))
                                        .font(CSTheme.textFont(size: 15, weight: .bold))
                                        .foregroundColor(CSTheme.textPrimary)
                                    Text(vm.selectedBLEDeviceName.isEmpty ? "Auto (First Matching ELM327)" : vm.selectedBLEDeviceName)
                                        .font(CSTheme.textFont(size: 12, weight: .medium))
                                        .foregroundColor(CSTheme.textSecondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if vm.isConnected {
                                    Button {
                                        scanner.stopScanning()
                                        vm.disconnect()
                                        dismiss()
                                    } label: {
                                        Text("Disconnect")
                                            .font(CSTheme.textFont(size: 13, weight: .bold))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 8)
                                            .background(CSTheme.disconnectRed)
                                            .cornerRadius(10)
                                    }
                                } else {
                                    Button {
                                        scanner.stopScanning()
                                        vm.setConnectionType(.ble)
                                        dismiss()
                                        vm.connectBLE()
                                    } label: {
                                        Text(vm.isConnecting ? "Connecting..." : "Connect")
                                            .font(CSTheme.textFont(size: 13, weight: .bold))
                                            .foregroundColor(.black)
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 8)
                                            .background(CSTheme.amber)
                                            .cornerRadius(10)
                                    }
                                    .disabled(vm.isConnecting)
                                }
                            }

                            if vm.selectedBLEDeviceID != nil && !vm.isConnected {
                                Button("Reset to Auto-Detect") {
                                    vm.selectBLEDevice(id: nil, name: "")
                                }
                                .font(CSTheme.textFont(size: 11.5, weight: .medium))
                                .foregroundColor(CSTheme.textSecondary)
                            }

                            if vm.isConnected || vm.connectionStage.isInProgress || vm.connectionStage.isFailure || vm.connectionStage.isRelinking {
                                ConnectionStageView(stage: vm.connectionStage, compact: true)
                                    .padding(.top, 4)
                            }
                        }
                        .padding(12)
                        .csCard(borderColor: vm.isConnected ? CSTheme.connectGreen.opacity(0.6) : CSTheme.border)

                        // Inline Bluetooth Scanner
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("NEARBY BLUETOOTH ADAPTERS")
                                    .font(CSTheme.textFont(size: 11, weight: .bold))
                                    .foregroundColor(CSTheme.textSecondary)
                                Spacer()
                                Toggle("", isOn: $includeAll)
                                    .labelsHidden()
                                Text("All BLE")
                                    .font(CSTheme.textFont(size: 11.5, weight: .medium))
                                    .foregroundColor(CSTheme.textSecondary)
                                Button {
                                    if scanner.isScanning {
                                        scanner.stopScanning()
                                    } else if !vm.isConnected {
                                        scanner.startScanning(includeAll: includeAll)
                                    }
                                } label: {
                                    Text(scanner.isScanning ? "Stop" : "Scan")
                                        .font(CSTheme.textFont(size: 12, weight: .bold))
                                        .foregroundColor(CSTheme.amber)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(CSTheme.surfaceElevated)
                                        .cornerRadius(6)
                                }
                            }
                            .onChange(of: includeAll) { newVal in
                                if !vm.isConnected {
                                    scanner.startScanning(includeAll: newVal)
                                }
                            }

                            if scanner.devices.isEmpty {
                                HStack(spacing: 10) {
                                    if scanner.isScanning {
                                        ProgressView()
                                    }
                                    Text(scanner.isScanning
                                         ? "Scanning for Bluetooth LE OBD-II adapters..."
                                         : scanner.bluetoothStateText)
                                        .font(CSTheme.textFont(size: 12.5, weight: .regular))
                                        .foregroundColor(CSTheme.textSecondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                                .csCard()
                            } else {
                                ForEach(scanner.devices) { dev in
                                    Button {
                                        scanner.stopScanning()
                                        vm.setConnectionType(.ble)
                                        vm.selectBLEDevice(id: dev.id, name: dev.name)
                                        dismiss()
                                        vm.connectBLE(deviceID: dev.id, deviceName: dev.name)
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: "wave.3.right")
                                                .foregroundColor(CSTheme.amber)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(dev.name)
                                                    .font(CSTheme.textFont(size: 14, weight: .semibold))
                                                    .foregroundColor(CSTheme.textPrimary)
                                                Text(dev.id.uuidString)
                                                    .font(CSTheme.textFont(size: 10))
                                                    .monospacedDigit()
                                                    .foregroundColor(CSTheme.textSecondary)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                            Text("\(dev.rssi) dBm")
                                                .font(CSTheme.textFont(size: 11.5, weight: .medium))
                                                .monospacedDigit()
                                                .foregroundColor(dev.rssi > -70 ? CSTheme.connectGreen : CSTheme.amber)
                                            Image(systemName: "chevron.right")
                                                .font(CSTheme.textFont(size: 11, weight: .semibold))
                                                .foregroundColor(CSTheme.textSecondary)
                                        }
                                        .padding(12)
                                        .csCard(borderColor: vm.selectedBLEDeviceID == dev.id ? CSTheme.amber : CSTheme.border)
                                    }
                                }
                            }
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("Bluetooth Connection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        scanner.stopScanning()
                        dismiss()
                    }
                }
            }
            .onAppear {
                vm.setConnectionType(.ble)
                // Already linked? Don't hunt for another adapter — the radio
                // scan competes with the live BLE link for airtime.
                if !vm.isConnected {
                    scanner.startScanning(includeAll: includeAll)
                }
            }
            .onDisappear {
                scanner.stopScanning()
            }
        }
    }
}

struct BLEDeviceSelectorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var vm: OBDViewModel
    @StateObject private var scanner = BLEDiscoveryScanner()
    @State private var includeAll = false
    let onSelect: (BLEDiscoveredDevice) -> Void

    var body: some View {
        NavigationView {
            ZStack {
                CSTheme.background.ignoresSafeArea()
                VStack(spacing: 10) {
                    HStack {
                        Text(scanner.bluetoothStateText)
                            .font(CSTheme.textFont(size: 12, weight: .semibold))
                            .foregroundColor(CSTheme.textSecondary)
                        Spacer()
                        Toggle("Show All BLE", isOn: $includeAll)
                            .labelsHidden()
                        Text("All BLE")
                            .font(CSTheme.textFont(size: 12, weight: .regular))
                            .foregroundColor(CSTheme.textSecondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .onChange(of: includeAll) { newVal in
                        if !vm.isConnected {
                            scanner.startScanning(includeAll: newVal)
                        }
                    }

                    ScrollView {
                        LazyVStack(spacing: 8) {
                            if scanner.devices.isEmpty {
                                VStack(spacing: 10) {
                                    if scanner.isScanning {
                                        ProgressView()
                                    }
                                    Text("Scanning for ELM327 Bluetooth LE adapters...\nMake sure your adapter is plugged into the OBD-II port.")
                                        .font(CSTheme.textFont(size: 13, weight: .regular))
                                        .foregroundColor(CSTheme.textSecondary)
                                        .multilineTextAlignment(.center)
                                }
                                .padding(28)
                                .frame(maxWidth: .infinity)
                                .csCard()
                            } else {
                                ForEach(scanner.devices) { dev in
                                    Button {
                                        scanner.stopScanning()
                                        onSelect(dev)
                                        dismiss()
                                    } label: {
                                        HStack {
                                            Image(systemName: "wave.3.right")
                                                .foregroundColor(CSTheme.amber)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(dev.name)
                                                    .font(CSTheme.textFont(size: 15, weight: .semibold))
                                                    .foregroundColor(CSTheme.textPrimary)
                                                Text(dev.id.uuidString)
                                                    .font(CSTheme.textFont(size: 10))
                                                    .monospacedDigit()
                                                    .foregroundColor(CSTheme.textSecondary)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                            Text("\(dev.rssi) dBm")
                                                .font(CSTheme.textFont(size: 12, weight: .medium))
                                                .monospacedDigit()
                                                .foregroundColor(dev.rssi > -70 ? CSTheme.connectGreen : CSTheme.amber)
                                        }
                                        .padding(12)
                                        .csCard()
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                    }

                    Button {
                        if scanner.isScanning {
                            scanner.stopScanning()
                        } else if !vm.isConnected {
                            scanner.startScanning(includeAll: includeAll)
                        }
                    } label: {
                        Text(scanner.isScanning ? "Stop Scan" : "Rescan")
                            .font(CSTheme.textFont(size: 15, weight: .bold))
                            .foregroundColor(.black)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(CSTheme.amber)
                            .cornerRadius(10)
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                }
            }
            .navigationTitle("Select BLE Adapter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        scanner.stopScanning()
                        dismiss()
                    }
                }
            }
            .onAppear {
                if !vm.isConnected {
                    scanner.startScanning(includeAll: includeAll)
                }
            }
            .onDisappear {
                scanner.stopScanning()
            }
        }
    }
}
