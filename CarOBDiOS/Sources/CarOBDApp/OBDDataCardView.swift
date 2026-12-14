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
