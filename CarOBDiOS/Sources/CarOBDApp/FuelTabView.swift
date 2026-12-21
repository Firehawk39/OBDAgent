import SwiftUI
import CarOBDCore

struct FuelTabView: View {
    @EnvironmentObject var vm: OBDViewModel
    @Environment(\.carobdThemeStamp) private var themeStamp
    @State private var showAddSheet = false

    var body: some View {
        let accent = csAccentColor(for: themeStamp)
        let stats = FuelLogStore.computeStats(for: vm.fuelLogs)
        ZStack {
            CSTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 12) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        CSDigitalTile(title: "PUMP ECONOMY", value: String(format: "%.1f", stats.avgKmPerLiter), unit: "km/L", accent: accent)
                        CSDigitalTile(title: "COST PER KM", value: String(format: "₹%.2f", stats.costPerKm), unit: "/km", accent: CSTheme.connectGreen)
                        CSDigitalTile(title: "TOTAL FUEL", value: String(format: "%.1f", stats.totalLiters), unit: "L", accent: CSTheme.cyanAccent)
                        CSDigitalTile(title: "TOTAL SPEND", value: String(format: "₹%.0f", stats.totalCost), unit: "", accent: CSTheme.textPrimary)
                    }

                    if vm.fuelLogs.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "fuelpump.fill")
                                .font(CSTheme.textFont(size: 32, weight: .regular))
                                .foregroundColor(accent)
                            Text("Log your tank fill-ups to track real pump km/L and running cost alongside OBD estimates.")
                                .font(CSTheme.textFont(size: 13, weight: .regular))
                                .foregroundColor(CSTheme.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(24)
                        .frame(maxWidth: .infinity)
                        .csCard()
                    } else {
                        ForEach(vm.fuelLogs) { entry in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(String(format: "%.2f L", entry.liters))
                                            .font(CSTheme.textFont(size: 15, weight: .bold))
                                            .foregroundColor(CSTheme.textPrimary)
                                        if entry.isFullTank {
                                            Text("FULL")
                                                .font(CSTheme.textFont(size: 9, weight: .bold))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 2)
                                                .background(accent.opacity(0.16))
                                                .foregroundColor(accent)
                                                .cornerRadius(4)
                                        }
                                    }
                                    Text(String(format: "%.0f km \u{2022} ₹%.2f/L", entry.odometerKm, entry.pricePerLiter))
                                        .font(CSTheme.textFont(size: 12, weight: .regular))
                                        .foregroundColor(CSTheme.textSecondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text(String(format: "₹%.0f", entry.totalCost))
                                        .font(CSTheme.headFont(size: 15, weight: .bold))
                                        .foregroundColor(accent)
                                    Text(entry.date, style: .date)
                                        .font(CSTheme.textFont(size: 10.5, weight: .regular))
                                        .foregroundColor(CSTheme.textSecondary)
                                }
                            }
                            .padding(12)
                            .csCard()
                            .contextMenu {
                                Button("Delete", role: .destructive) {
                                    vm.deleteFuelLog(id: entry.id)
                                }
                            }
                        }
                    }
                }
                .padding(12)
            }
        }
        .navigationTitle("Fuel")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showAddSheet = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .foregroundColor(accent)
                }
            }
        }
        .sheet(isPresented: $showAddSheet) {
            AddFuelSheet()
        }
    }
}

private struct AddFuelSheet: View {
    @EnvironmentObject var vm: OBDViewModel
    @Environment(\.carobdThemeStamp) private var themeStamp
    @Environment(\.dismiss) private var dismiss
    @State private var odometerText = ""
    @State private var litersText = ""
    @State private var priceText = ""
    @State private var isFull = true
    @State private var note = ""

    var body: some View {
        let accent = csAccentColor(for: themeStamp)
        let accentFG = csAccentForeground(for: themeStamp)
        NavigationView {
            ZStack {
                CSTheme.background.ignoresSafeArea()
                VStack(spacing: 12) {
                    fieldRow("Odometer (km)", text: $odometerText, keyboard: .decimalPad)
                    fieldRow("Fuel Volume (Liters)", text: $litersText, keyboard: .decimalPad)
                    fieldRow("Price per Liter (₹)", text: $priceText, keyboard: .decimalPad)
                    Toggle("Full Tank Fill-Up", isOn: $isFull)
                        .foregroundColor(CSTheme.textPrimary)
                        .padding(12)
                        .csCard()
                    fieldRow("Station / Note", text: $note, keyboard: .default)
                    Spacer()
                    Button("Save Fill-Up") {
                        let odo = Double(odometerText) ?? vm.effectiveOdometerKm
                        let lit = Double(litersText) ?? 0
                        let pr = Double(priceText) ?? vm.settings.fuelPricePerLiter
                        if lit > 0 {
                            vm.addFuelLog(FuelFillUpRecord(
                                odometerKm: odo,
                                liters: lit,
                                pricePerLiter: pr,
                                isFullTank: isFull,
                                stationNote: note
                            ))
                            dismiss()
                        }
                    }
                    .font(CSTheme.textFont(size: 16, weight: .bold))
                    .foregroundColor(accentFG)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(accent)
                    .cornerRadius(12)
                }
                .onAppear {
                    if priceText.isEmpty {
                        let p = vm.settings.fuelPricePerLiter
                        priceText = String(format: p.truncatingRemainder(dividingBy: 1) == 0 ? "%.0f" : "%.2f", p)
                    }
                }
                .padding()
            }
            .navigationTitle("Add Fill-Up")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                odometerText = String(format: "%.0f", vm.effectiveOdometerKm)
            }
        }
    }

    private func fieldRow(_ label: String, text: Binding<String>, keyboard: UIKeyboardType) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(CSTheme.textFont(size: 11, weight: .semibold))
                .foregroundColor(CSTheme.textSecondary)
            TextField(label, text: text)
                .keyboardType(keyboard)
                .padding(10)
                .background(CSTheme.surface)
                .cornerRadius(10)
                .foregroundColor(CSTheme.textPrimary)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(CSTheme.border, lineWidth: 1))
        }
    }
}

