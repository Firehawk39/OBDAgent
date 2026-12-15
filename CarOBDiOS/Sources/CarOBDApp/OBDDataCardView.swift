import SwiftUI
import CarOBDCore

struct OBDDataCardView: View {
    let trip: TripRecord
    @Binding var selectedChannel: Int
    let channels: [String]
    
    var body: some View {
        let vals = seriesValues(for: selectedChannel)
        let speedVals = trip.telemetryPoints.map(\.speedKmh)
        let unit = channelUnit(for: selectedChannel)
        let minV = vals.min() ?? 0
        let avgV = vals.isEmpty ? 0 : vals.reduce(0, +) / Double(vals.count)
        let maxV = vals.max() ?? fallbackPeak(for: selectedChannel)
        
        VStack(alignment: .leading, spacing: 10) {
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
                        let filteredVals = CSChartMath.applyDeadband(vals, threshold: selectedChannel == 3 ? 1.0 : 0.0)
                        filledLineChart(filteredVals, size: geo.size, color: selectedChannel == 0 ? CSTheme.cyanAccent : CSTheme.amber, minSpan: channelMinSpan(for: selectedChannel))
                        if selectedChannel == 1 && speedVals.count >= 2 {
                            lineOnlyChart(speedVals, size: geo.size, color: CSTheme.cyanAccent, minSpan: channelMinSpan(for: 0))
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
    
    private func channelMinSpan(for idx: Int) -> Double {
        switch idx {
        case 0: return 10   // Speed
        case 1: return 500  // RPM
        case 2: return 10   // Throttle %
        default: return 30  // Coolant °C
        }
    }

    @ViewBuilder
    private func filledLineChart(_ pts: [Double], size: CGSize, color: Color, minSpan: Double) -> some View {
        let smooth = CSChartMath.smoothPoints(pts, passes: 2)
        let range = CSChartMath.scaledRange(for: smooth, minSpan: minSpan)
        let minV = range.minV
        let span = range.span
        let coords: [CGPoint] = smooth.enumerated().map { i, v in
            let x = size.width * CGFloat(i) / CGFloat(max(1, smooth.count - 1))
            let y = size.height - ((CGFloat(v - minV) / CGFloat(span)) * (size.height - 16) + 8)
            return CGPoint(x: x, y: y)
        }
        ZStack {
            Path { p in
                p.addPath(CSChartMath.smoothCurvePath(coords))
                if let last = coords.last, let first = coords.first {
                    p.addLine(to: CGPoint(x: last.x, y: size.height))
                    p.addLine(to: CGPoint(x: first.x, y: size.height))
                    p.closeSubpath()
                }
            }
            .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0.03)], startPoint: .top, endPoint: .bottom))
            
            CSChartMath.smoothCurvePath(coords)
                .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
    }
    
    private func lineOnlyChart(_ pts: [Double], size: CGSize, color: Color, minSpan: Double) -> Path {
        let smooth = CSChartMath.smoothPoints(pts, passes: 2)
        let range = CSChartMath.scaledRange(for: smooth, minSpan: minSpan)
        let minV = range.minV
        let span = range.span
        let coords: [CGPoint] = smooth.enumerated().map { i, v in
            let x = size.width * CGFloat(i) / CGFloat(max(1, smooth.count - 1))
            let y = size.height - ((CGFloat(v - minV) / CGFloat(span)) * (size.height - 16) + 8)
            return CGPoint(x: x, y: y)
        }
        return CSChartMath.smoothCurvePath(coords)
    }
}
