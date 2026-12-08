import SwiftUI

enum CSTheme {
    static var isLight: Bool = UserDefaults.standard.bool(forKey: "CarOBD.LightTheme")

    // Signature Car Scanner palette extracted from CarScannerMaui
    static let brandBlue = Color(red: 0.0, green: 0.447, blue: 0.737)       // #0072BC
    static var iconBlue: Color {
        isLight ? brandBlue : Color(red: 0.16, green: 0.62, blue: 0.96)
    }
    static let darkNavy = Color(red: 0.027, green: 0.165, blue: 0.447)      // #072A72
    static let headerBlue = Color(red: 0.071, green: 0.290, blue: 0.627)    // #124AA0
    static var background: Color {
        isLight ? Color(red: 0.945, green: 0.957, blue: 0.976) : Color(red: 0.067, green: 0.086, blue: 0.122)
    }
    static var surface: Color {
        isLight ? Color.white : Color(red: 0.106, green: 0.133, blue: 0.184)
    }
    static var surfaceElevated: Color {
        isLight ? Color(red: 0.90, green: 0.92, blue: 0.95) : Color(red: 0.137, green: 0.173, blue: 0.239)
    }
    static var border: Color {
        isLight ? Color(red: 0.84, green: 0.87, blue: 0.92) : Color(red: 0.176, green: 0.220, blue: 0.298)
    }
    static var textPrimary: Color {
        isLight ? Color(red: 0.09, green: 0.12, blue: 0.18) : Color.white
    }
    static var textSecondary: Color {
        isLight ? Color(red: 0.40, green: 0.46, blue: 0.54) : Color(red: 0.62, green: 0.68, blue: 0.77)
    }

    static let connectGreen = Color(red: 0.263, green: 0.627, blue: 0.278)  // #43A047
    static let disconnectRed = Color(red: 0.898, green: 0.224, blue: 0.208) // #E53935
    static let warningAmber = Color(red: 1.0, green: 0.702, blue: 0.0)      // #FFB300
    static let cyanAccent = Color(red: 0.0, green: 0.675, blue: 0.757)      // #00ACC1
    static let indigoAccent = Color(red: 0.161, green: 0.384, blue: 1.0)    // #2962FF
}

struct CSCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 10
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
    func csCard(cornerRadius: CGFloat = 10, borderColor: Color = CSTheme.border, backgroundColor: Color = CSTheme.surface) -> some View {
        modifier(CSCardModifier(cornerRadius: cornerRadius, borderColor: borderColor, backgroundColor: backgroundColor))
    }
}

// MARK: - Car Scanner Home Grid Tile (Uniform Car Scanner Outline Look)

struct CSHomeTile: View {
    let title: String
    let systemImage: String
    var tint: Color = CSTheme.iconBlue
    var badge: String? = nil
    var compact: Bool = false

    var body: some View {
        VStack(spacing: compact ? 5 : 8) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: systemImage)
                    .font(.system(size: compact ? 22 : 27, weight: .regular))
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
        .csCard(cornerRadius: 8)
    }
}

// MARK: - Responsive Car Scanner Analog/Digital Arc Gauge (Portrait & Landscape)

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

    private var progress: Double {
        let span = max(1e-3, maxValue - minValue)
        return min(1.0, max(0.0, (value - minValue) / span))
    }

    var body: some View {
        let activeColor = hudMirrored ? Color.green : accent
        let startTrim: CGFloat = 0.14
        let sweepSpan: CGFloat = 0.72

        GeometryReader { geo in
            let availW = max(60, geo.size.width - 12)
            let availH = max(60, geo.size.height - 28)
            let dialSize = min(availW, availH)
            let strokeW = max(5, dialSize * 0.065)

            VStack(spacing: 3) {
                Spacer(minLength: 0)

                ZStack {
                    Circle()
                        .trim(from: startTrim, to: startTrim + sweepSpan)
                        .stroke(CSTheme.textPrimary.opacity(0.12), style: StrokeStyle(lineWidth: strokeW, lineCap: .butt))
                        .rotationEffect(.degrees(90))

                    if let redStart = redlineStart, maxValue > minValue {
                        let redRatio = min(1.0, max(0.0, (redStart - minValue) / (maxValue - minValue)))
                        Circle()
                            .trim(from: startTrim + sweepSpan * redRatio, to: startTrim + sweepSpan)
                            .stroke(Color.red.opacity(0.65), style: StrokeStyle(lineWidth: strokeW, lineCap: .butt))
                            .rotationEffect(.degrees(90))
                    }

                    Circle()
                        .trim(from: startTrim, to: startTrim + sweepSpan * progress)
                        .stroke(activeColor, style: StrokeStyle(lineWidth: strokeW, lineCap: .butt))
                        .rotationEffect(.degrees(90))
                        .animation(.easeOut(duration: 0.15), value: progress)

                    ForEach(0..<11, id: \.self) { idx in
                        let frac = Double(idx) / 10.0
                        let deg = -130.0 + frac * 260.0
                        Rectangle()
                            .fill(CSTheme.textPrimary.opacity(idx % 2 == 0 ? 0.55 : 0.25))
                            .frame(width: idx % 2 == 0 ? 2 : 1, height: max(4, dialSize * (idx % 2 == 0 ? 0.055 : 0.035)))
                            .offset(y: -(dialSize / 2) + strokeW + 4)
                            .rotationEffect(.degrees(deg))
                    }

                    let needleAngle = -130.0 + progress * 260.0
                    VStack(spacing: 0) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(hudMirrored ? Color.green : Color(red: 1.0, green: 0.32, blue: 0.22))
                            .frame(width: max(2, dialSize * 0.018), height: dialSize * 0.34)
                        Spacer()
                    }
                    .frame(height: dialSize * 0.68)
                    .rotationEffect(.degrees(needleAngle))
                    .animation(.easeOut(duration: 0.15), value: progress)

                    Circle()
                        .fill(Color(white: 0.22))
                        .frame(width: max(7, dialSize * 0.075), height: max(7, dialSize * 0.075))

                    VStack(spacing: 0) {
                        Spacer()
                        Text(String(format: format, value))
                            .font(.system(size: max(14, dialSize * 0.16), weight: .bold, design: .monospaced))
                            .foregroundColor(hudMirrored ? .green : CSTheme.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text(unit)
                            .font(.system(size: max(9, dialSize * 0.075), weight: .medium))
                            .foregroundColor(hudMirrored ? .green.opacity(0.8) : CSTheme.textSecondary)
                    }
                    .padding(.bottom, max(4, dialSize * 0.07))
                }
                .frame(width: dialSize, height: dialSize)

                Text(title)
                    .font(.system(size: isLarge ? 13 : 11, weight: .semibold))
                    .foregroundColor(hudMirrored ? .green : CSTheme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
        }
        .background(hudMirrored ? Color.black : CSTheme.surface)
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(hudMirrored ? Color.green.opacity(0.35) : CSTheme.border, lineWidth: 1)
        )
    }
}

// MARK: - Car Scanner Digital Readout Tile

struct CSDigitalTile: View {
    let title: String
    let value: String
    let unit: String
    var accent: Color = CSTheme.brandBlue
    var hudMirrored: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(hudMirrored ? .green.opacity(0.8) : CSTheme.textSecondary)
                .lineLimit(1)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 22, weight: .bold, design: .monospaced))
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
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(hudMirrored ? Color.black : CSTheme.surface)
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(hudMirrored ? Color.green.opacity(0.35) : CSTheme.border, lineWidth: 1)
        )
    }
}

// MARK: - Car Scanner Settings Row

struct CSSettingsRow: View {
    let title: String
    var subtitle: String? = nil
    let systemImage: String
    var tint: Color = CSTheme.iconBlue
    var trailingText: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(tint)
                .frame(width: 30, height: 30)
                .background(tint.opacity(0.14))
                .cornerRadius(7)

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
        .csCard(cornerRadius: 10)
    }
}
