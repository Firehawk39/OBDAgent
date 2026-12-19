import SwiftUI
import CarOBDCore

struct TripDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.carobdThemeStamp) private var themeStamp
    @EnvironmentObject var vm: OBDViewModel
    let trip: TripRecord
    let isImperial: Bool
    @State private var selectedChannel = 2
    @State private var dismissDragOffset: CGFloat = 0

    private let channels = ["Speed", "RPM", "Throttle", "Coolant"]

    private static let dateRangeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()

    private static let timeOnlyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        return f
    }()

    var body: some View {
        let accent = csAccentColor(for: themeStamp)

        NavigationView {
            GeometryReader { geo in
                let isWide = geo.size.width > geo.size.height

                ZStack {
                    CSTheme.background.ignoresSafeArea()

                    VStack(spacing: 0) {
                        Capsule()
                            .fill(CSTheme.textSecondary.opacity(0.35))
                            .frame(width: 38, height: 4)
                            .frame(maxWidth: .infinity)
                            .frame(height: 18)
                            .contentShape(Rectangle())
                            .gesture(dismissDragGesture)

                        if isWide {
                            HStack(alignment: .top, spacing: 14) {
                                mapCard
                                    .frame(width: geo.size.width * 0.50)
                                    .frame(maxHeight: .infinity)

                                ScrollView {
                                    VStack(spacing: 12) {
                                        heroHeader
                                        locationTimelineCard(accent: accent)
                                        statGrid(accent: accent)
                                        ConsumptionCardView(trip: trip)
                                        OBDDataCardView(trip: trip, selectedChannel: $selectedChannel, channels: channels)
                                    }
                                    .padding(.bottom, 12)
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .padding(.horizontal, 12)
                            .padding(.bottom, 12)
                        } else {
                            ScrollView {
                                VStack(spacing: 12) {
                                    heroHeader
                                    mapCard
                                        .frame(height: 220)
                                    locationTimelineCard(accent: accent)
                                    statGrid(accent: accent)
                                    ConsumptionCardView(trip: trip)
                                    OBDDataCardView(trip: trip, selectedChannel: $selectedChannel, channels: channels)
                                }
                                .padding(.horizontal, 12)
                                .padding(.bottom, 12)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .font(CSTheme.textFont(size: 15, weight: .semibold))
                        .foregroundColor(accent)
                }
            }
        }
        .navigationViewStyle(.stack)
        .offset(y: dismissDragOffset)
    }

    private var dismissDragGesture: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { value in
                guard value.translation.height > 0,
                      value.translation.height > abs(value.translation.width) else { return }
                dismissDragOffset = value.translation.height
            }
            .onEnded { value in
                if value.translation.height > 90 || value.predictedEndTranslation.height > 140 {
                    dismiss()
                } else {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        dismissDragOffset = 0
                    }
                }
            }
    }

    private var heroHeader: some View {
        let distVal = isImperial ? trip.distanceKm * 0.621371 : trip.distanceKm
        let distUnit = isImperial ? "mi" : "km"
        let vehicleTitle = "i20 N Line"
        let dateStr = Self.dateRangeFormatter.string(from: trip.startTime)
        let startStr = Self.timeOnlyFormatter.string(from: trip.startTime)
        let endStr = Self.timeOnlyFormatter.string(from: trip.endTime)

        return VStack(spacing: 4) {
            Text(String(format: "%.1f %@", distVal, distUnit))
                .font(CSTheme.headFont(size: 38, weight: .bold))
                .monospacedDigit()
                .foregroundColor(CSTheme.textPrimary)
            Text(vehicleTitle)
                .font(CSTheme.textFont(size: 13.5, weight: .medium))
                .foregroundColor(CSTheme.textSecondary)
            Text("\(dateStr) at \(startStr) – \(endStr)")
                .font(CSTheme.textFont(size: 12, weight: .regular))
                .foregroundColor(CSTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    private var mapCard: some View {
        RouteMapView(
            trip: trip,
            isImperial: isImperial,
            startAddress: trip.startPlace,
            endAddress: trip.endPlace
        )
        .cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(CSTheme.border, lineWidth: 1))
    }

    private func locationTimelineCard(accent: Color) -> some View {
        let startCoord = trip.routePoints.first.map { String(format: "%.5f, %.5f", $0.latitude, $0.longitude) }
        let endCoord = trip.routePoints.last.map { String(format: "%.5f, %.5f", $0.latitude, $0.longitude) }

        return VStack(alignment: .leading, spacing: 6) {
            TimelineRow(
                title: trip.startPlace,
                coordinates: startCoord,
                time: trip.startTime,
                icon: "mappin.and.ellipse",
                color: accent
            )

            Rectangle()
                .fill(CSTheme.border)
                .frame(width: 1.5, height: 18)
                .padding(.leading, 11)

            TimelineRow(
                title: trip.endPlace,
                coordinates: endCoord,
                time: trip.endTime,
                icon: "flag.checkered",
                color: accent
            )
        }
        .padding(14)
        .csCard()
    }

    private func statGrid(accent: Color) -> some View {
        let speedScale = isImperial ? 0.621371 : 1.0
        let speedUnit = isImperial ? "mph" : "km/h"

        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            statTile(icon: "clock", label: "Duration", value: formatDuration(trip.drivingSeconds), accent: accent)
            statTile(icon: "gauge", label: "Avg Speed", value: String(format: "%.0f %@", trip.avgSpeedKmh * speedScale, speedUnit), accent: accent)
            statTile(icon: "speedometer", label: "Top Speed", value: String(format: "%.0f %@", trip.maxSpeedKmh * speedScale, speedUnit), accent: accent)
            statTile(icon: "waveform.path.ecg", label: "Max RPM", value: String(format: "%.0f rpm", trip.maxRPM), accent: accent)
            statTile(icon: "exclamationmark.triangle", label: "Harsh Brakes", value: "\(trip.harshBrakingCount)", accent: accent)
            statTile(icon: "bolt.fill", label: "Rapid Accels", value: "\(trip.rapidAccelCount)", accent: accent)
            statTile(icon: "pause.circle", label: "Stops", value: "\(trip.stopsCount)", accent: accent)
            statTile(icon: "arrow.up.right", label: "Elevation Gain", value: String(format: "%.0f m", trip.elevationGainMeters), accent: accent)
        }
    }

    private func statTile(icon: String, label: String, value: String, accent: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(CSTheme.textFont(size: 14, weight: .semibold))
                .foregroundColor(accent)
                .frame(width: 30, height: 30)
                .background(accent.opacity(0.16))
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(CSTheme.textFont(size: 11, weight: .regular))
                    .foregroundColor(CSTheme.textSecondary)
                Text(value)
                    .font(CSTheme.headFont(size: 16, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(CSTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .csCard()
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m) min"
    }
}
