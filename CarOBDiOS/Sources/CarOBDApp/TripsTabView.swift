import SwiftUI
import CarOBDCore

struct TripsTabView: View {
    @Environment(\.carobdThemeStamp) private var themeStamp
    @EnvironmentObject var vm: OBDViewModel
    @State private var selectedTrip: TripRecord?
    @State private var isSelecting = false
    @State private var selectedTripIDs: Set<UUID> = []
    @State private var showDeleteConfirm = false

    var body: some View {
        let accent = csAccentColor(for: themeStamp)

        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    // Active Trip & Data Recording Header Card
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(vm.activeTrip.isActive ? "Active Drive Recording" : "Drive Log")
                                    .font(CSTheme.textFont(size: 15, weight: .bold))
                                    .foregroundColor(CSTheme.textPrimary)
                                Text(vm.activeTrip.isActive
                                     ? String(format: "%.2f km \u{2022} %d stops \u{2022} %.0f km/h max", vm.activeTrip.distanceKm, vm.activeTrip.stopsCount, vm.activeTrip.maxSpeedKmh)
                                     : "Auto-records GPS routes & OBD telemetry when polling starts.")
                                    .font(CSTheme.textFont(size: 12, weight: .regular))
                                    .foregroundColor(vm.activeTrip.isActive ? CSTheme.connectGreen : CSTheme.textSecondary)
                            }
                            Spacer()
                            Button(vm.activeTrip.isActive ? "End & Save" : "Start") {
                                if vm.activeTrip.isActive {
                                    vm.finishAndSaveTrip()
                                } else {
                                    vm.startTrip()
                                }
                            }
                            .font(CSTheme.textFont(size: 12, weight: .bold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(vm.activeTrip.isActive ? CSTheme.amber : CSTheme.connectGreen)
                            .cornerRadius(8)
                        }

                        NavigationLink(destination: DataRecordingView()) {
                            HStack {
                                Image(systemName: "waveform.path.ecg")
                                    .foregroundColor(CSTheme.amber)
                                Text("Data Recording & CSV Replay (\(vm.importedLogs.count) logs)")
                                    .font(CSTheme.textFont(size: 13, weight: .semibold))
                                    .foregroundColor(CSTheme.textPrimary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(CSTheme.textFont(size: 11, weight: .regular))
                                    .foregroundColor(CSTheme.textSecondary)
                            }
                            .padding(10)
                            .background(CSTheme.surfaceElevated)
                            .cornerRadius(10)
                        }
                    }
                    .padding(12)
                    .csCard()

                    if vm.savedTrips.isEmpty {

                        VStack(spacing: 8) {
                            Image(systemName: "map.fill")
                                .font(CSTheme.textFont(size: 34, weight: .regular))
                                .foregroundColor(CSTheme.textSecondary)
                            Text("No saved trips yet. Start live polling or tap Start above to log your first drive.")
                                .font(CSTheme.textFont(size: 13, weight: .regular))
                                .foregroundColor(CSTheme.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(28)
                        .frame(maxWidth: .infinity)
                        .csCard()

                    } else {
                        ForEach(vm.savedTrips) { trip in
                            let isSelected = selectedTripIDs.contains(trip.id)
                            Button {
                                if isSelecting {
                                    if isSelected {
                                        selectedTripIDs.remove(trip.id)
                                    } else {
                                        selectedTripIDs.insert(trip.id)
                                    }
                                } else {
                                    selectedTrip = trip
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    if isSelecting {
                                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                            .font(CSTheme.textFont(size: 20, weight: .semibold))
                                            .foregroundColor(isSelected ? accent : CSTheme.textSecondary)
                                    }

                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            Text("\(trip.startPlace) \u{2192} \(trip.endPlace)")
                                                .font(CSTheme.textFont(size: 15, weight: .semibold))
                                                .foregroundColor(CSTheme.textPrimary)
                                                .lineLimit(1)
                                            Spacer()
                                            Text(String(format: "%.1f km", trip.distanceKm))
                                                .font(CSTheme.headFont(size: 14, weight: .bold))
                                                .monospacedDigit()
                                                .foregroundColor(accent)
                                        }

                                        HStack(spacing: 12) {
                                            Label(String(format: "%.1f km/L", trip.avgKmPerLiter), systemImage: "fuelpump")
                                            Label(String(format: "%.0f rpm max", trip.maxRPM), systemImage: "gauge")
                                            Label("\(trip.stopsCount) stops", systemImage: "pause.circle")
                                        }
                                        .font(CSTheme.textFont(size: 11.5, weight: .regular))
                                        .foregroundColor(CSTheme.textSecondary)
                                    }
                                }
                                .padding(12)
                                .csCard()
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14)
                                        .stroke(isSelecting && isSelected ? accent : Color.clear, lineWidth: 1.5)
                                )
                            }
                            .contextMenu {
                                if !isSelecting {
                                    Button {
                                        isSelecting = true
                                        selectedTripIDs = [trip.id]
                                    } label: {
                                        Label("Select Trips", systemImage: "checkmark.circle")
                                    }
                                    Button(role: .destructive) {
                                        selectedTripIDs = [trip.id]
                                        showDeleteConfirm = true
                                    } label: {
                                        Label("Delete Trip", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(12)
            }
            .navigationTitle("Trips")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !vm.savedTrips.isEmpty {
                    ToolbarItem(placement: .navigationBarLeading) {
                        if isSelecting {
                            let allSelected = selectedTripIDs.count == vm.savedTrips.count
                            Button(allSelected ? "Deselect All" : "Select All") {
                                if allSelected {
                                    selectedTripIDs.removeAll()
                                } else {
                                    selectedTripIDs = Set(vm.savedTrips.map(\.id))
                                }
                            }
                            .font(CSTheme.textFont(size: 14, weight: .semibold))
                            .foregroundColor(accent)
                        }
                    }

                    ToolbarItemGroup(placement: .navigationBarTrailing) {
                        if isSelecting {
                            Button(role: .destructive) {
                                showDeleteConfirm = true
                            } label: {
                                Label(
                                    selectedTripIDs.isEmpty ? "Delete" : "Delete (\(selectedTripIDs.count))",
                                    systemImage: "trash"
                                )
                                .font(CSTheme.textFont(size: 14, weight: .semibold))
                            }
                            .foregroundColor(selectedTripIDs.isEmpty ? CSTheme.textSecondary : .red)
                            .disabled(selectedTripIDs.isEmpty)

                            Button("Done") {
                                isSelecting = false
                                selectedTripIDs.removeAll()
                            }
                            .font(CSTheme.textFont(size: 14, weight: .semibold))
                            .foregroundColor(accent)
                        } else {
                            Button("Select") {
                                isSelecting = true
                            }
                            .font(CSTheme.textFont(size: 14, weight: .semibold))
                            .foregroundColor(accent)
                        }
                    }
                }
            }
            .alert(
                "Delete \(selectedTripIDs.count) \(selectedTripIDs.count == 1 ? "Trip" : "Trips")?",
                isPresented: $showDeleteConfirm
            ) {
                Button("Delete", role: .destructive) {
                    vm.deleteTrips(ids: selectedTripIDs)
                    selectedTripIDs.removeAll()
                    isSelecting = false
                }
                Button("Cancel", role: .cancel) {
                    if !isSelecting {
                        selectedTripIDs.removeAll()
                    }
                }
            } message: {
                Text("This permanently removes the selected trip\(selectedTripIDs.count == 1 ? "" : "s") from your drive log.")
            }
            .fullScreenCover(item: $selectedTrip) { trip in
                TripDetailView(trip: trip, isImperial: vm.settings.speedUnit == .mph)
            }
        }
    }
}
