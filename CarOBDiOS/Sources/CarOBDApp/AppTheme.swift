import SwiftUI

enum AccentColorPreset: Int, CaseIterable, Identifiable {
    case amberGold = 0
    case hyundaiNBlue = 1
    case performanceRed = 2
    case electricCyan = 3
    case emeraldGreen = 4
    case violet = 5
    case pureWhite = 6

    var id: Int { rawValue }

    var name: String {
        switch self {
        case .amberGold: return "Amber Gold"
        case .hyundaiNBlue: return "N Blue"
        case .performanceRed: return "Sport Red"
        case .electricCyan: return "Cyan"
        case .emeraldGreen: return "Emerald"
        case .violet: return "Violet"
        case .pureWhite: return "White"
        }
    }

    var color: Color {
        switch self {
        case .amberGold: return Color(red: 0.961, green: 0.651, blue: 0.137)     // #F5A623
        case .hyundaiNBlue: return Color(red: 0.25, green: 0.64, blue: 0.98)
        case .performanceRed: return Color(red: 0.96, green: 0.26, blue: 0.24)
        case .electricCyan: return Color(red: 0.0, green: 0.78, blue: 0.88)
        case .emeraldGreen: return Color(red: 0.20, green: 0.80, blue: 0.45)
        case .violet: return Color(red: 0.66, green: 0.36, blue: 0.96)
        case .pureWhite: return Color(red: 0.92, green: 0.94, blue: 0.97)
        }
    }
    var uiColor: UIColor {
        switch self {
        case .amberGold: return UIColor(red: 0.961, green: 0.651, blue: 0.137, alpha: 1.0)
        case .hyundaiNBlue: return UIColor(red: 0.25, green: 0.64, blue: 0.98, alpha: 1.0)
        case .performanceRed: return UIColor(red: 0.96, green: 0.26, blue: 0.24, alpha: 1.0)
        case .electricCyan: return UIColor(red: 0.0, green: 0.78, blue: 0.88, alpha: 1.0)
        case .emeraldGreen: return UIColor(red: 0.20, green: 0.80, blue: 0.45, alpha: 1.0)
        case .violet: return UIColor(red: 0.66, green: 0.36, blue: 0.96, alpha: 1.0)
        case .pureWhite: return UIColor(red: 0.35, green: 0.40, blue: 0.48, alpha: 1.0)
        }
    }
}

enum CSTheme {
    static var isLight: Bool = UserDefaults.standard.bool(forKey: "CarOBD.LightTheme")
    static var accentIndex: Int = UserDefaults.standard.integer(forKey: "CarOBD.AccentIndex")

    // Core OLED + Customizable Accent Infotainment Palette
    static var brandBlue: Color { amber }
    static var amber: Color {
        (AccentColorPreset(rawValue: accentIndex) ?? .amberGold).color
    }
    static var amberSoft: Color {
        amber.opacity(0.16)
    }

    static var iconBlue: Color { amber }
    static let darkNavy = Color(red: 0.027, green: 0.165, blue: 0.447)
    static let headerBlue = Color(red: 0.071, green: 0.290, blue: 0.627)

    static var background: Color {
        isLight ? Color(red: 0.949, green: 0.957, blue: 0.973) : Color.black
    }
    static var surface: Color {
        isLight ? Color.white : Color(red: 0.078, green: 0.078, blue: 0.086) // #141416
    }
    static var surfaceElevated: Color {
        isLight ? Color(red: 0.91, green: 0.93, blue: 0.96) : Color(red: 0.118, green: 0.118, blue: 0.133) // #1E1E22
    }
    static var border: Color {
        isLight ? Color(red: 0.85, green: 0.88, blue: 0.92) : Color(red: 0.157, green: 0.157, blue: 0.176) // #28282D
    }
    static var textPrimary: Color {
        isLight ? Color(red: 0.08, green: 0.10, blue: 0.14) : Color.white
    }
    static var textSecondary: Color {
        isLight ? Color(red: 0.42, green: 0.47, blue: 0.54) : Color(red: 0.56, green: 0.58, blue: 0.62)
    }

    static let connectGreen = Color(red: 0.20, green: 0.78, blue: 0.35)
    static let disconnectRed = Color(red: 0.96, green: 0.26, blue: 0.21)
    static let warningAmber = amber
    static let cyanAccent = Color(red: 0.12, green: 0.68, blue: 0.98)
    static let indigoAccent = Color(red: 0.35, green: 0.45, blue: 1.0)
}

struct CSCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 14
    var borderColor: Color = CSTheme.border
    var backgroundColor: Color = CSTheme.surface

    func body(content: Content) -> some View {
        content
            .background(backgroundColor)
            .cornerRadius(cornerRadius)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(borderColor, lineWidth: 1)
            )
    }
}

extension View {
    func csCard(cornerRadius: CGFloat = 14, borderColor: Color = CSTheme.border, backgroundColor: Color = CSTheme.surface) -> some View {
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

    private var progress: Double {
        let span = max(1e-3, maxValue - minValue)
        return min(1.0, max(0.0, (value - minValue) / span))
    }

    var body: some View {
        let startTrim: CGFloat = 0.14
        let sweepSpan: CGFloat = 0.72
        let activeColor = hudMirrored ? Color.green : CSTheme.amber

        GeometryReader { geo in
            let dialSize = min(max(64, geo.size.width - 14), max(64, geo.size.height - 24))
            let strokeW = max(7, dialSize * 0.115)

            ZStack(alignment: .topLeading) {
                Image(systemName: iconName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(CSTheme.textSecondary.opacity(0.65))
                    .padding(7)

                VStack(spacing: 2) {
                    Spacer(minLength: 2)
                    ZStack {
                        Circle()
                            .trim(from: startTrim, to: startTrim + sweepSpan)
                            .stroke(CSTheme.textPrimary.opacity(0.10), style: StrokeStyle(lineWidth: strokeW, lineCap: .butt))
                            .rotationEffect(.degrees(90))

                        Circle()
                            .trim(from: startTrim, to: startTrim + sweepSpan * progress)
                            .stroke(
                                AngularGradient(
                                    gradient: Gradient(colors: [activeColor.opacity(0.35), activeColor]),
                                    center: .center,
                                    startAngle: .degrees(140),
                                    endAngle: .degrees(140 + 260 * progress)
                                ),
                                style: StrokeStyle(lineWidth: strokeW, lineCap: .butt)
                            )
                            .rotationEffect(.degrees(90))
                            .animation(.easeOut(duration: 0.15), value: progress)

                        ForEach(0..<13, id: \.self) { idx in
                            let frac = Double(idx) / 12.0
                            let deg = -130.0 + frac * 260.0
                            Rectangle()
                                .fill(CSTheme.textPrimary.opacity(idx % 3 == 0 ? 0.5 : 0.2))
                                .frame(width: 1, height: idx % 3 == 0 ? 5 : 3)
                                .offset(y: -(dialSize / 2) + 3)
                                .rotationEffect(.degrees(deg))
                        }

                        VStack(spacing: 0) {
                            Text(String(format: format, value))
                                .font(.system(size: max(15, dialSize * 0.22), weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(hudMirrored ? .green : CSTheme.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                            Text(unit)
                                .font(.system(size: max(8.5, dialSize * 0.095), weight: .medium))
                                .foregroundColor(hudMirrored ? .green.opacity(0.8) : CSTheme.textSecondary)
                            Text(title)
                                .font(.system(size: max(8, dialSize * 0.085)))
                                .foregroundColor(CSTheme.textSecondary.opacity(0.8))
                                .lineLimit(1)
                        }
                        .padding(.top, 4)
                    }
                    .frame(width: dialSize, height: dialSize)

                    Text(title)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(CSTheme.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(hudMirrored ? Color.black : CSTheme.surface)
        .cornerRadius(14)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(hudMirrored ? Color.green.opacity(0.35) : CSTheme.border, lineWidth: 1)
        )
    }
}

// MARK: - 2. Area-Fill Live Sparkline Tile (Image 1 Coolant / Outside Style)

struct WRAreaSparkTile: View {
    let title: String
    let valueText: String
    let unit: String
    let iconName: String
    let history: [Double]
    var accent: Color = CSTheme.amber
    var hudMirrored: Bool = false

    var body: some View {
        let activeColor = hudMirrored ? Color.green : accent
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(valueText)
                            .font(.system(size: 20, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(hudMirrored ? .green : CSTheme.textPrimary)
                        Text(unit)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(CSTheme.textSecondary)
                    }
                    Text(title)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(CSTheme.textSecondary)
                }
                Spacer()
                Image(systemName: iconName)
                    .font(.system(size: 12))
                    .foregroundColor(CSTheme.textSecondary.opacity(0.75))
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)

            GeometryReader { geo in
                let pts = history.count >= 2 ? history : [0.3, 0.35, 0.32, 0.4]
                let minV = pts.min() ?? 0
                let maxV = pts.max() ?? 1
                let span = max(1e-3, maxV - minV)

                ZStack(alignment: .bottom) {
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: geo.size.height))
                        for (idx, val) in pts.enumerated() {
                            let x = geo.size.width * CGFloat(idx) / CGFloat(max(1, pts.count - 1))
                            let y = geo.size.height - ((CGFloat(val - minV) / CGFloat(span)) * (geo.size.height * 0.72) + 4)
                            p.addLine(to: CGPoint(x: x, y: y))
                        }
                        p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height))
                        p.closeSubpath()
                    }
                    .fill(
                        LinearGradient(
                            colors: [activeColor.opacity(0.45), activeColor.opacity(0.04)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    Path { p in
                        for (idx, val) in pts.enumerated() {
                            let x = geo.size.width * CGFloat(idx) / CGFloat(max(1, pts.count - 1))
                            let y = geo.size.height - ((CGFloat(val - minV) / CGFloat(span)) * (geo.size.height * 0.72) + 4)
                            if idx == 0 { p.move(to: CGPoint(x: x, y: y)) }
                            else { p.addLine(to: CGPoint(x: x, y: y)) }
                        }
                    }
                    .stroke(activeColor, lineWidth: 2)
                }
            }
            .clipped()

            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(CSTheme.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 6)
        }
        .background(hudMirrored ? Color.black : CSTheme.surface)
        .cornerRadius(14)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(hudMirrored ? Color.green.opacity(0.35) : CSTheme.border, lineWidth: 1)
        )
    }
}

// MARK: - 3. Boxed Odometer LCD Tile (Image 1 Odometer Style)

struct WROdometerTile: View {
    let valueText: String
    let unit: String
    var hudMirrored: Bool = false

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Image(systemName: "speedometer")
                    .font(.system(size: 11))
                    .foregroundColor(CSTheme.textSecondary.opacity(0.7))
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.top, 6)

            Spacer(minLength: 0)

            VStack(spacing: 1) {
                Text(valueText)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(hudMirrored ? .green : CSTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(unit)
                    .font(.system(size: 10))
                    .foregroundColor(CSTheme.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .padding(.horizontal, 6)
            .background(CSTheme.background.opacity(0.75))
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(CSTheme.border, lineWidth: 1)
            )
            .padding(.horizontal, 8)

            Spacer(minLength: 0)

            Text("Odometer")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(CSTheme.textSecondary)
                .padding(.bottom, 6)
        }
        .background(hudMirrored ? Color.black : CSTheme.surface)
        .cornerRadius(14)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(hudMirrored ? Color.green.opacity(0.35) : CSTheme.border, lineWidth: 1)
        )
    }
}

// MARK: - 4. Grouped 3-Bar Metric Tile (Image 1 Fuel / Air Style)

struct WRBarMetricItem {
    let icon: String
    let valueText: String
    let unit: String
    let ratio: Double
}

struct WRGroupedBarTile: View {
    let title: String
    let headerIcon: String
    let items: [WRBarMetricItem]
    var hudMirrored: Bool = false

    var body: some View {
        let activeColor = hudMirrored ? Color.green : CSTheme.amber
        VStack(spacing: 5) {
            HStack {
                Image(systemName: headerIcon)
                    .font(.system(size: 11))
                    .foregroundColor(CSTheme.textSecondary.opacity(0.7))
                Spacer()
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(CSTheme.textSecondary)
            }
            .padding(.horizontal, 8)
            .padding(.top, 6)

            VStack(spacing: 6) {
                ForEach(0..<items.count, id: \.self) { idx in
                    let item = items[idx]
                    VStack(spacing: 2) {
                        HStack(spacing: 4) {
                            Image(systemName: item.icon)
                                .font(.system(size: 9.5))
                                .foregroundColor(CSTheme.textSecondary)
                            Spacer()
                            Text(item.valueText)
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(hudMirrored ? .green : CSTheme.textPrimary)
                            Text(item.unit)
                                .font(.system(size: 9))
                                .foregroundColor(CSTheme.textSecondary)
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(CSTheme.textPrimary.opacity(0.08))
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: [activeColor.opacity(0.4), activeColor],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(width: max(4, geo.size.width * min(1.0, max(0.0, item.ratio))))
                                    .animation(.easeOut(duration: 0.22), value: item.ratio)
                            }
                        }
                        .frame(height: 4)
                    }
                }
            }
            .padding(.horizontal, 8)

            Spacer(minLength: 2)

            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(CSTheme.textSecondary)
                .padding(.bottom, 6)
        }
        .background(hudMirrored ? Color.black : CSTheme.surface)
        .cornerRadius(14)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(hudMirrored ? Color.green.opacity(0.35) : CSTheme.border, lineWidth: 1)
        )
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
                    .font(.system(size: compact ? 22 : 26, weight: .regular))
                    .foregroundColor(tint)
                    .frame(width: 40, height: compact ? 28 : 34)

                if let badge = badge, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(tint.opacity(0.22))
                        .foregroundColor(tint)
                        .cornerRadius(4)
                        .offset(x: 16, y: -4)
                }
            }

            Text(title)
                .font(.system(size: compact ? 11.5 : 13, weight: .medium))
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
    var accent: Color = CSTheme.amber
    var hudMirrored: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(hudMirrored ? .green.opacity(0.8) : CSTheme.textSecondary)
                .lineLimit(1)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(hudMirrored ? .green : accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 2)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 10.5, weight: .medium))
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
    var tint: Color = CSTheme.amber
    var trailingText: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(tint)
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.15))
                .cornerRadius(8)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(CSTheme.textPrimary)
                if let subtitle = subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundColor(CSTheme.textSecondary)
                        .lineLimit(2)
                }
            }

            Spacer()

            if let trailing = trailingText, !trailing.isEmpty {
                Text(trailing)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(CSTheme.textSecondary)
            }

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(CSTheme.textSecondary.opacity(0.6))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .csCard(cornerRadius: 12)
    }
}
