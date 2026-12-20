import SwiftUI

private struct CarOBDThemeStampKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    var carobdThemeStamp: Int {
        get { self[CarOBDThemeStampKey.self] }
        set { self[CarOBDThemeStampKey.self] = newValue }
    }
}

/// Resolves an accent color from a theme stamp (`stamp % 100` selects the
/// accent preset; `stamp >= 100` means light mode). Reusable OLED components
/// read the stamp so they re-render the instant the user changes accent/theme —
/// their stored inputs (title/value) do not change, so without this dependency
/// SwiftUI would skip them and the old accent would linger until a page rebuild.
func csAccentColor(for stamp: Int) -> Color {
    (AccentColorPreset(rawValue: stamp % 100) ?? .limeVolt).color
}

enum AccentColorPreset: Int, CaseIterable, Identifiable {
    case amberGold = 0
    case hyundaiNBlue = 1
    case performanceRed = 2
    case electricCyan = 3
    case violet = 5
    case pureWhite = 6
    case sunsetCoral = 7
    case limeVolt = 8
    case magenta = 9

    var id: Int { rawValue }

    var name: String {
        switch self {
        case .amberGold: return "Amber Gold"
        case .hyundaiNBlue: return "N Blue"
        case .performanceRed: return "Sport Red"
        case .electricCyan: return "Cyan"
        case .violet: return "Violet"
        case .pureWhite: return "White"
        case .sunsetCoral: return "Coral"
        case .limeVolt: return "Volt Lime"
        case .magenta: return "Magenta"
        }
    }

    var color: Color {
        switch self {
        case .amberGold: return Color(red: 0.961, green: 0.651, blue: 0.137)     // #F5A623
        case .hyundaiNBlue: return Color(red: 0.25, green: 0.64, blue: 0.98)
        case .performanceRed: return Color(red: 0.96, green: 0.26, blue: 0.24)
        case .electricCyan: return Color(red: 0.0, green: 0.78, blue: 0.88)
        case .violet: return Color(red: 0.66, green: 0.36, blue: 0.96)
        case .pureWhite: return Color(red: 0.92, green: 0.94, blue: 0.97)
        case .sunsetCoral: return Color(red: 1.0, green: 0.42, blue: 0.29)
        case .limeVolt: return Color(red: 0.64, green: 0.90, blue: 0.21)
        case .magenta: return Color(red: 0.93, green: 0.28, blue: 0.60)
        }
    }
    var uiColor: UIColor {
        switch self {
        case .amberGold: return UIColor(red: 0.961, green: 0.651, blue: 0.137, alpha: 1.0)
        case .hyundaiNBlue: return UIColor(red: 0.25, green: 0.64, blue: 0.98, alpha: 1.0)
        case .performanceRed: return UIColor(red: 0.96, green: 0.26, blue: 0.24, alpha: 1.0)
        case .electricCyan: return UIColor(red: 0.0, green: 0.78, blue: 0.88, alpha: 1.0)
        case .violet: return UIColor(red: 0.66, green: 0.36, blue: 0.96, alpha: 1.0)
        case .pureWhite: return UIColor(red: 0.35, green: 0.40, blue: 0.48, alpha: 1.0)
        case .sunsetCoral: return UIColor(red: 1.0, green: 0.42, blue: 0.29, alpha: 1.0)
        case .limeVolt: return UIColor(red: 0.64, green: 0.90, blue: 0.21, alpha: 1.0)
        case .magenta: return UIColor(red: 0.93, green: 0.28, blue: 0.60, alpha: 1.0)
        }
    }

    /// Alternate app-icon asset name passed to `UIApplication.shared.setAlternateIconName`.
    /// `nil` means the primary icon (limeVolt ships as the default AppIcon).
    var alternateIconName: String? {
        switch self {
        case .amberGold: return "AppIconAmberGold"
        case .hyundaiNBlue: return "AppIconNBlue"
        case .performanceRed: return "AppIconSportRed"
        case .electricCyan: return "AppIconCyan"
        case .violet: return "AppIconViolet"
        case .pureWhite: return "AppIconWhite"
        case .sunsetCoral: return "AppIconCoral"
        case .limeVolt: return nil
        case .magenta: return "AppIconMagenta"
        }
    }

    static var savedAccentIndex: Int {
        (UserDefaults.standard.object(forKey: "CarOBD.AccentIndex") as? Int) ?? AccentColorPreset.limeVolt.rawValue
    }
}

enum CSTheme {
    static var isLight: Bool = UserDefaults.standard.bool(forKey: "CarOBD.LightTheme")
    static var accentIndex: Int = AccentColorPreset.savedAccentIndex

    /// Optimization: true if device is an iPhone SE 1st Gen or similar small/legacy device.
    /// Used to automatically scale down render fidelity (e.g. drop shadows).
    static let isLegacyDevice: Bool = {
        #if targetEnvironment(simulator)
        return false
        #else
        var systemInfo = utsname()
        uname(&systemInfo)
        let machineMirror = Mirror(reflecting: systemInfo.machine)
        let identifier = machineMirror.children.reduce("") { identifier, element in
            guard let value = element.value as? Int8, value != 0 else { return identifier }
            return identifier + String(UnicodeScalar(UInt8(value)))
        }
        // iPhone8,4 is SE 1st Gen.
        return identifier == "iPhone8,4" || UIScreen.main.bounds.height <= 568
        #endif
    }()

    private static var fontAvailability: [String: Bool] = [:]

    // Core OLED + Customizable Accent Infotainment Palette
    static var brandBlue: Color { amber }
    static var amber: Color {
        (AccentColorPreset(rawValue: accentIndex) ?? .limeVolt).color
    }
    static var amberSoft: Color {
        amber.opacity(0.16)
    }

    static var iconBlue: Color { amber }
    static let darkNavy = Color(red: 0.027, green: 0.165, blue: 0.447)
    static let headerBlue = Color(red: 0.071, green: 0.290, blue: 0.627)

    private static func dynamicColor(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .light ? light : dark })
    }

    static let background: Color = dynamicColor(
        light: UIColor(red: 0.949, green: 0.957, blue: 0.973, alpha: 1.0),
        dark: .black
    )
    static let surface: Color = dynamicColor(
        light: .white,
        dark: UIColor(red: 0.090, green: 0.094, blue: 0.114, alpha: 1.0) // #17181D
    )
    static let surfaceElevated: Color = dynamicColor(
        light: UIColor(red: 0.91, green: 0.93, blue: 0.96, alpha: 1.0),
        dark: UIColor(red: 0.118, green: 0.118, blue: 0.133, alpha: 1.0) // #1E1E22
    )
    static let border: Color = dynamicColor(
        light: UIColor(red: 0.85, green: 0.88, blue: 0.92, alpha: 1.0),
        dark: UIColor(red: 0.157, green: 0.157, blue: 0.176, alpha: 1.0) // #28282D
    )
    static let textPrimary: Color = dynamicColor(
        light: UIColor(red: 0.08, green: 0.10, blue: 0.14, alpha: 1.0),
        dark: .white
    )
    static let textSecondary: Color = dynamicColor(
        light: UIColor(red: 0.42, green: 0.47, blue: 0.54, alpha: 1.0),
        dark: UIColor(red: 0.56, green: 0.58, blue: 0.62, alpha: 1.0)
    )

    static let connectGreen = Color(red: 0.20, green: 0.78, blue: 0.35)
    static let disconnectRed = Color(red: 0.96, green: 0.26, blue: 0.21)
    static var warningAmber: Color { amber }
    static let cyanAccent = Color(red: 0.12, green: 0.68, blue: 0.98)
    static let indigoAccent = Color(red: 0.35, green: 0.45, blue: 1.0)

    static func headFont(size: CGFloat, weight: Font.Weight = .medium) -> Font {
        let name: String
        switch weight {
        case .bold, .semibold, .heavy, .black:
            name = "HyundaiSansHeadOffice-Bold"
        case .medium:
            name = "HyundaiSansHeadOffice-Medium"
        default:
            name = "HyundaiSansHeadOffice-Regular"
        }
        
        if fontAvailability[name] ?? (UIFont(name: name, size: size) != nil) {
            fontAvailability[name] = true
            return .custom(name, size: size)
        }
        fontAvailability[name] = false
        return .system(size: size, weight: weight, design: .rounded)
    }

    static func textFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let name: String
        switch weight {
        case .bold, .semibold, .heavy, .black:
            name = "HyundaiSansTextOffice-Bold"
        case .medium:
            name = "HyundaiSansTextOffice-Medium"
        default:
            name = "HyundaiSansTextOffice-Regular"
        }

        if fontAvailability[name] ?? (UIFont(name: name, size: size) != nil) {
            fontAvailability[name] = true
            return .custom(name, size: size)
        }
        fontAvailability[name] = false
        return .system(size: size, weight: weight)
    }
}

struct RollingNumberText: View {
    let value: Double
    let minValue: Double
    let maxValue: Double
    let format: String
    var isActive: Bool = true
    var isItalic: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var motion = GaugeMotionEngine()

    private func normalized(_ v: Double) -> Double {
        let span = max(1e-3, maxValue - minValue)
        return min(1.0, max(0.0, (v - minValue) / span))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / (CSTheme.isLegacyDevice ? 30.0 : 60.0),
                                paused: !isActive || scenePhase != .active)) { context in
            let shown: Double = {
                if reduceMotion || value > maxValue {
                    motion.snap(to: normalized(value))
                    return value
                }
                motion.advance(to: context.date)
                return minValue + motion.progress * (maxValue - minValue)
            }()
            if isItalic {
                Text(String(format: format, shown)).italic()
            } else {
                Text(String(format: format, shown))
            }
        }
        .onAppear { motion.snap(to: normalized(value)) }
        .onChange(of: value) { newValue in
            motion.setTarget(normalized(newValue))
            if reduceMotion { motion.snapToTarget() }
        }
    }
}

struct CSCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 15
    var borderColor: Color? = nil
    var backgroundColor: Color? = nil
    @Environment(\.carobdThemeStamp) private var themeStamp

    func body(content: Content) -> some View {
        let accent = (AccentColorPreset(rawValue: themeStamp % 100) ?? .limeVolt).color
        let isLight = themeStamp >= 100
        let resolvedBg = backgroundColor ?? (isLight ? Color.white : Color(red: 0.03, green: 0.035, blue: 0.05))
        return content
            .background(
                ZStack {
                    resolvedBg
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        LinearGradient(
                            colors: [
                                Color.clear,
                                accent.opacity(isLight ? 0.16 : 0.34)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 160)
                    }
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                Group {
                    if let customBorder = borderColor {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .stroke(customBorder, lineWidth: 1)
                    } else {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .stroke(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(isLight ? 0.65 : 0.18),
                                        accent.opacity(0.38)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1
                            )
                    }
                }
            )
            .shadow(color: Color.black.opacity((isLight ? 0.06 : 0.40) * (CSTheme.isLegacyDevice ? 0 : 1)), radius: 8, x: 0, y: 4)
    }
}

extension View {
    func csCard(cornerRadius: CGFloat = 14, borderColor: Color? = nil, backgroundColor: Color? = nil) -> some View {
        modifier(CSCardModifier(cornerRadius: cornerRadius, borderColor: borderColor, backgroundColor: backgroundColor))
    }
}

struct ScalePressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.965 : 1.0)
            .opacity(configuration.isPressed ? 0.92 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.78), value: configuration.isPressed)
    }
}

// MARK: - 1. Radial Amber-Gold Arc Gauge Tile (Image 1 Style)

struct WRRadialGaugeTile: View {
    let title: String
    let value: Double
    let minValue: Double
    let maxValue: Double
    let unit: String
    let format: String
    let iconName: String
    var hudMirrored: Bool = false
    /// Pages keep their tiles alive inside a paging TabView. Only the visible
    /// page should run a render clock.
    var isActive: Bool = true
    /// Smoothly interpolates the numeric readout in lockstep with the gauge arc.
    var animateDigits: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.carobdThemeStamp) private var themeStamp
    @State private var motion = GaugeMotionEngine()

    private var progress: Double {
        let span = max(1e-3, maxValue - minValue)
        return min(1.0, max(0.0, (value - minValue) / span))
    }

    var body: some View {
        let startTrim: CGFloat = 0.14
        let sweepSpan: CGFloat = 0.72
        let activeColor = hudMirrored ? Color.green : csAccentColor(for: themeStamp)

        GeometryReader { geo in
            let dialSize = min(max(68, geo.size.width - 2), max(68, geo.size.height - 2))
            let strokeW = max(11, dialSize * 0.21)
            let ringInset = strokeW * 0.5 + 3

            ZStack(alignment: .topLeading) {
                Image(systemName: iconName)
                    .font(CSTheme.textFont(size: 11, weight: .medium))
                    .foregroundColor(CSTheme.textSecondary.opacity(0.65))
                    .padding(7)

                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    ZStack {
                        // Outer bezel ring
                        Circle()
                            .stroke(CSTheme.textPrimary.opacity(0.22), lineWidth: 1)

                        // Animated track + sweep. Only the arc geometry animates
                        // on the display clock; the numeric text below is static.
                        // Ticks are drawn inside the Canvas to save 150 layers.
                        TimelineView(.animation(minimumInterval: 1.0 / (CSTheme.isLegacyDevice ? 30.0 : 60.0),
                                                paused: !isActive || scenePhase != .active)) { context in
                            ZStack {
                                Canvas { ctx, size in
                                    if reduceMotion {
                                        motion.snap(to: progress)
                                    } else {
                                        motion.advance(to: context.date)
                                    }
                                    
                                    // Draw ticks
                                    for idx in 0..<25 {
                                        let frac = Double(idx) / 24.0
                                        let deg = -130.0 + frac * 260.0
                                        let isMajor = idx % 4 == 0
                                        drawTick(ctx: ctx, size: size, angle: deg, isMajor: isMajor, dialSize: dialSize)
                                    }

                                    drawGaugeArc(
                                        ctx: ctx,
                                        size: size,
                                        strokeW: strokeW,
                                        ringInset: ringInset,
                                        startTrim: startTrim,
                                        sweepSpan: sweepSpan,
                                        progress: motion.progress,
                                        color: activeColor
                                    )
                                }

                                if animateDigits {
                                    let shown = reduceMotion || value > maxValue
                                        ? value
                                        : (minValue + motion.progress * (maxValue - minValue))
                                    gaugeReadout(displayedValue: shown, dialSize: dialSize)
                                }
                            }
                        }
                        .onAppear { motion.snap(to: progress) }
                        .onChange(of: value) { newValue in
                            motion.setTarget(normalizedProgress(for: newValue))
                            if reduceMotion { motion.snapToTarget() }
                        }

                        if !animateDigits {
                            gaugeReadout(displayedValue: value, dialSize: dialSize)
                        }

                        VStack {
                            Spacer()
                            Text(title)
                                .font(CSTheme.textFont(size: max(8.5, dialSize * 0.095), weight: .medium))
                                .foregroundColor(CSTheme.textSecondary.opacity(0.9))
                                .lineLimit(1)
                                .padding(.bottom, max(4, dialSize * 0.07))
                        }
                    }
                    .frame(width: dialSize, height: dialSize)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .csCard(cornerRadius: 14, borderColor: hudMirrored ? Color.green.opacity(0.35) : nil, backgroundColor: hudMirrored ? Color.black : nil)
    }

    private func gaugeReadout(displayedValue: Double, dialSize: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text(String(format: format, displayedValue))
                .font(CSTheme.headFont(size: max(16, dialSize * 0.24), weight: .medium))
                .monospacedDigit()
                .foregroundColor(hudMirrored ? .green : CSTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(unit)
                .font(CSTheme.textFont(size: max(9, dialSize * 0.10), weight: .medium))
                .foregroundColor(hudMirrored ? .green.opacity(0.8) : CSTheme.textSecondary)
        }
        .padding(.bottom, dialSize * 0.06)
    }

    private func normalizedProgress(for value: Double) -> Double {
        let span = max(1e-3, maxValue - minValue)
        return min(1.0, max(0.0, (value - minValue) / span))
    }

    private func drawTick(ctx: GraphicsContext, size: CGSize, angle: Double, isMajor: Bool, dialSize: CGFloat) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = dialSize / 2
        let tickLen: CGFloat = isMajor ? 5 : 3
        let color = CSTheme.textPrimary.opacity(isMajor ? 0.55 : 0.22)
        
        let rad = (angle - 90.0) * .pi / 180.0
        let p1 = CGPoint(
            x: center.x + (radius - 3) * cos(rad),
            y: center.y + (radius - 3) * sin(rad)
        )
        let p2 = CGPoint(
            x: center.x + (radius - 3 - tickLen) * cos(rad),
            y: center.y + (radius - 3 - tickLen) * sin(rad)
        )
        
        var path = Path()
        path.move(to: p1)
        path.addLine(to: p2)
        ctx.stroke(path, with: .color(color), lineWidth: 1)
    }

    private func drawGaugeArc(ctx: GraphicsContext,
                              size: CGSize,
                              strokeW: CGFloat,
                              ringInset: CGFloat,
                              startTrim: CGFloat,
                              sweepSpan: CGFloat,
                              progress: Double,
                              color: Color) {
        let radius = max(1, min(size.width, size.height) / 2 - ringInset)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let startDeg = Double(startTrim) * 360.0 + 90.0
        let spanDeg = Double(sweepSpan) * 360.0

        let track = Path { path in
            path.addArc(center: center,
                        radius: radius,
                        startAngle: .degrees(startDeg),
                        endAngle: .degrees(startDeg + spanDeg),
                        clockwise: false)
        }
        ctx.stroke(track,
                   with: .color(CSTheme.textPrimary.opacity(0.07)),
                   style: StrokeStyle(lineWidth: strokeW, lineCap: .butt))

        let clamped = min(1, max(0, progress))
        guard clamped > 0.005 else { return }
        let active = Path { path in
            path.addArc(center: center,
                        radius: radius,
                        startAngle: .degrees(startDeg),
                        endAngle: .degrees(startDeg + spanDeg * clamped),
                        clockwise: false)
        }
        ctx.stroke(active,
                   with: .color(color),
                   style: StrokeStyle(lineWidth: strokeW, lineCap: .butt))
    }
}

// MARK: - 2. Area-Fill Live Sparkline Tile (Image 1 Coolant / Outside Style)

enum CSChartMath {
    /// Holds the last plotted anchor until a sample moves by at least `threshold`.
    static func applyDeadband(_ pts: [Double], threshold: Double) -> [Double] {
        guard threshold > 0, let first = pts.first else { return pts }
        var result: [Double] = []
        result.reserveCapacity(pts.count)
        var anchor = first
        result.append(anchor)
        for v in pts.dropFirst() {
            if abs(v - anchor) >= threshold {
                anchor = v
            }
            result.append(anchor)
        }
        return result
    }

    static func scaledRange(for pts: [Double], minSpan: Double) -> (minV: Double, span: Double) {
        let rawMin = pts.min() ?? 0
        let rawMax = pts.max() ?? 1
        let rawSpan = rawMax - rawMin
        let span = max(minSpan, rawSpan)
        let minV = rawSpan < minSpan ? ((rawMin + rawMax) / 2.0 - span / 2.0) : rawMin
        return (minV, span)
    }

    /// Stepped Y-axis scaling for live scrolling charts so small ripples do not shift the entire axis vertically.
    static func stabilizedRange(for pts: [Double], minSpan: Double) -> (minV: Double, span: Double) {
        let rawMin = pts.min() ?? 0
        let rawMax = pts.max() ?? 1
        let step = max(0.5, minSpan / 4.0)
        let flooredMin = floor(rawMin / step) * step
        let ceiledMax = ceil(rawMax / step) * step
        let rawSpan = ceiledMax - flooredMin
        if rawSpan >= minSpan {
            return (flooredMin, rawSpan)
        }
        let pad = floor(((minSpan - rawSpan) / 2.0) / step) * step
        let minV = flooredMin - pad
        return (minV, max(minSpan, ceiledMax - minV))
    }

    static func smoothPoints(_ pts: [Double], passes: Int = 2) -> [Double] {
        guard pts.count >= 4, passes > 0 else { return pts }
        var cur = pts
        for _ in 0..<passes {
            var next = cur
            for i in 1..<(cur.count - 1) {
                next[i] = cur[i - 1] * 0.25 + cur[i] * 0.5 + cur[i + 1] * 0.25
            }
            cur = next
        }
        return cur
    }

    static func smoothCurvePath(_ coords: [CGPoint]) -> Path {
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

struct WRAreaSparkTile: View {
    let title: String
    let valueText: String
    let unit: String
    let iconName: String
    let history: [Double]
    var accent: Color? = nil
    var hudMirrored: Bool = false
    var minSpan: Double = 30.0
    var deadband: Double = 1.0

    @Environment(\.carobdThemeStamp) private var themeStamp

    var body: some View {
        let activeColor = hudMirrored ? Color.green : (accent ?? csAccentColor(for: themeStamp))
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(valueText)
                            .font(CSTheme.headFont(size: 20, weight: .semibold))
                            .monospacedDigit()
                            .foregroundColor(hudMirrored ? .green : CSTheme.textPrimary)
                        Text(unit)
                            .font(CSTheme.textFont(size: 11, weight: .medium))
                            .foregroundColor(CSTheme.textSecondary)
                    }
                }
                Spacer()
                Image(systemName: iconName)
                    .font(CSTheme.textFont(size: 12, weight: .regular))
                    .foregroundColor(CSTheme.textSecondary.opacity(0.75))
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)

            GeometryReader { geo in
                if history.isEmpty {
                    Text("No data")
                        .font(CSTheme.textFont(size: 10, weight: .medium))
                        .foregroundColor(CSTheme.textSecondary.opacity(0.6))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                let seedHistory = history.count == 1 ? [history[0], history[0]] : history
                let pts = CSChartMath.smoothPoints(CSChartMath.applyDeadband(seedHistory, threshold: deadband), passes: 2)
                let range = CSChartMath.stabilizedRange(for: pts, minSpan: minSpan)
                let minV = range.minV
                let span = range.span
                let coords: [CGPoint] = pts.enumerated().map { idx, val in
                    let x = geo.size.width * CGFloat(idx) / CGFloat(max(1, pts.count - 1))
                    let y = geo.size.height - ((CGFloat(val - minV) / CGFloat(span)) * (geo.size.height * 0.72) + 4)
                    return CGPoint(x: x, y: y)
                }

                ZStack(alignment: .bottom) {
                    Path { p in
                        let line = CSChartMath.smoothCurvePath(coords)
                        p.addPath(line)
                        if let last = coords.last, let first = coords.first {
                            p.addLine(to: CGPoint(x: last.x, y: geo.size.height))
                            p.addLine(to: CGPoint(x: first.x, y: geo.size.height))
                            p.closeSubpath()
                        }
                    }
                    .fill(
                        LinearGradient(
                            colors: [activeColor.opacity(0.45), activeColor.opacity(0.04)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    CSChartMath.smoothCurvePath(coords)
                        .stroke(activeColor, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
                }
            }
            .clipped()

            Text(title)
                .font(CSTheme.textFont(size: 11, weight: .medium))
                .foregroundColor(CSTheme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 6)
        }
        .csCard(cornerRadius: 14, borderColor: hudMirrored ? Color.green.opacity(0.35) : nil, backgroundColor: hudMirrored ? Color.black : nil)
    }
}

// MARK: - 4. Grouped 3-Bar Metric Tile (Image 1 Fuel / Air Style)

struct WRBarMetricItem {
    let icon: String
    var label: String? = nil
    let valueText: String
    let unit: String
    let ratio: Double
}

struct WRGroupedBarTile: View {
    let title: String
    let headerIcon: String
    let items: [WRBarMetricItem]
    var hudMirrored: Bool = false

    @Environment(\.carobdThemeStamp) private var themeStamp

    var body: some View {
        let activeColor = hudMirrored ? Color.green : csAccentColor(for: themeStamp)
        VStack(spacing: 6) {
            HStack {
                Image(systemName: headerIcon)
                    .font(CSTheme.textFont(size: 11, weight: .regular))
                    .foregroundColor(CSTheme.textSecondary.opacity(0.7))
                Spacer()
                Text(title)
                    .font(CSTheme.textFont(size: 11, weight: .semibold))
                    .foregroundColor(CSTheme.textSecondary)
            }
            .padding(.horizontal, 9)
            .padding(.top, 7)

            Spacer(minLength: 2)

            VStack(spacing: 8) {
                ForEach(0..<items.count, id: \.self) { idx in
                    let item = items[idx]
                    VStack(spacing: 3) {
                        HStack(spacing: 4) {
                            Image(systemName: item.icon)
                                .font(CSTheme.textFont(size: 10, weight: .regular))
                                .foregroundColor(CSTheme.textSecondary)
                            if let label = item.label, !label.isEmpty {
                                Text(label)
                                    .font(CSTheme.textFont(size: 9.5, weight: .semibold))
                                    .foregroundColor(CSTheme.textSecondary)
                            }
                            Spacer()
                            Text(item.valueText)
                                .font(CSTheme.headFont(size: 12.5, weight: .semibold))
                                .monospacedDigit()
                                .foregroundColor(hudMirrored ? .green : CSTheme.textPrimary)
                            Text(item.unit)
                                .font(CSTheme.textFont(size: 9.5, weight: .regular))
                                .foregroundColor(CSTheme.textSecondary)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(CSTheme.textPrimary.opacity(0.09))
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(
                                        LinearGradient(
                                            colors: [activeColor.opacity(0.22), activeColor.opacity(0.75), activeColor],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(width: max(5, geo.size.width * min(1.0, max(0.0, item.ratio))))
                                    .animation(CSTheme.isLegacyDevice ? nil : .spring(response: 0.34, dampingFraction: 0.85), value: item.ratio)
                            }
                        }
                        .frame(height: 6)
                    }
                }
            }
            .padding(.horizontal, 9)
            .padding(.bottom, 8)
        }
        .csCard(cornerRadius: 14, borderColor: hudMirrored ? Color.green.opacity(0.35) : nil, backgroundColor: hudMirrored ? Color.black : nil)
    }
}

// MARK: - Legacy/Shared Components (Updated to Amber-Gold OLED)

struct CSHomeTile: View {
    let title: String
    let systemImage: String
    var tint: Color = CSTheme.amber
    var badge: String? = nil
    var compact: Bool = false

    var body: some View {
        VStack(spacing: compact ? 5 : 8) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: systemImage)
                    .font(CSTheme.textFont(size: compact ? 22 : 26, weight: .regular))
                    .foregroundColor(tint)
                    .frame(width: 40, height: compact ? 28 : 34)

                if let badge = badge, !badge.isEmpty {
                    Text(badge)
                        .font(CSTheme.textFont(size: 9, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(tint.opacity(0.22))
                        .foregroundColor(tint)
                        .cornerRadius(4)
                        .offset(x: 16, y: -4)
                }
            }

            Text(title)
                .font(CSTheme.textFont(size: compact ? 11.5 : 13, weight: .medium))
                .foregroundColor(CSTheme.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: compact ? 68 : 88)
        .padding(.horizontal, 6)
        .padding(.vertical, compact ? 6 : 9)
        .csCard(cornerRadius: 12)
    }
}

struct CSCircularGauge: View {
    let title: String
    let value: Double
    let minValue: Double
    let maxValue: Double
    var redlineStart: Double? = nil
    let unit: String
    let format: String
    let accent: Color
    var hudMirrored: Bool = false
    var isLarge: Bool = false

    var body: some View {
        WRRadialGaugeTile(
            title: title,
            value: value,
            minValue: minValue,
            maxValue: maxValue,
            unit: unit,
            format: format,
            iconName: "gauge",
            hudMirrored: hudMirrored
        )
    }
}

struct CSDigitalTile: View {
    let title: String
    let value: String
    let unit: String
    var accent: Color? = nil
    var hudMirrored: Bool = false

    @Environment(\.carobdThemeStamp) private var themeStamp

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(CSTheme.textFont(size: 10.5, weight: .semibold))
                .foregroundColor(hudMirrored ? .green.opacity(0.8) : CSTheme.textSecondary)
                .lineLimit(1)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(CSTheme.headFont(size: 22, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(hudMirrored ? .green : (accent ?? csAccentColor(for: themeStamp)))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 2)
                if !unit.isEmpty {
                    Text(unit)
                        .font(CSTheme.textFont(size: 10.5, weight: .medium))
                        .foregroundColor(hudMirrored ? .green.opacity(0.75) : CSTheme.textSecondary)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(hudMirrored ? Color.black : CSTheme.surface)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(hudMirrored ? Color.green.opacity(0.35) : CSTheme.border, lineWidth: 1)
        )
    }
}

struct CSSettingsRow: View {
    let title: String
    var subtitle: String? = nil
    let systemImage: String
    var tint: Color? = nil
    var trailingText: String? = nil
    @Environment(\.carobdThemeStamp) private var themeStamp

    var body: some View {
        let activeTint = tint ?? csAccentColor(for: themeStamp)
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(CSTheme.textFont(size: 17, weight: .medium))
                .foregroundColor(activeTint)
                .frame(width: 32, height: 32)
                .background(activeTint.opacity(0.15))
                .cornerRadius(8)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(CSTheme.textFont(size: 15, weight: .medium))
                    .foregroundColor(CSTheme.textPrimary)
                if let subtitle = subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(CSTheme.textFont(size: 12, weight: .regular))
                        .foregroundColor(CSTheme.textSecondary)
                        .lineLimit(2)
                }
            }

            Spacer()

            if let trailing = trailingText, !trailing.isEmpty {
                Text(trailing)
                    .font(CSTheme.textFont(size: 12, weight: .medium))
                    .foregroundColor(CSTheme.textSecondary)
            }

            Image(systemName: "chevron.right")
                .font(CSTheme.textFont(size: 12, weight: .semibold))
                .foregroundColor(CSTheme.textSecondary.opacity(0.6))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .csCard(cornerRadius: 12)
    }
}
