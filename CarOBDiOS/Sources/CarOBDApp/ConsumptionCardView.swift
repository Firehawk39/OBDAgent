import SwiftUI
import CarOBDCore

struct ConsumptionCardView: View {
    @Environment(\.carobdThemeStamp) private var themeStamp
    let trip: TripRecord
    
    var body: some View {
        let accent = csAccentColor(for: themeStamp)
        VStack(alignment: .leading, spacing: 10) {
            Text("Trip Consumption")
                .font(CSTheme.textFont(size: 14, weight: .bold))
                .foregroundColor(CSTheme.textPrimary)
            
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                CSDigitalTile(title: "Distance", value: String(format: "%.1f", trip.distanceKm), unit: "km", accent: accent)
                CSDigitalTile(title: "Fuel Used", value: String(format: "%.1f", trip.fuelUsedLiters), unit: "L", accent: CSTheme.cyanAccent)
                CSDigitalTile(title: "Avg Economy", value: String(format: "%.2f", trip.avgKmPerLiter), unit: "km/L", accent: CSTheme.connectGreen)
                
                if trip.fuelCost > 0 {
                    CSDigitalTile(title: "Total Cost", value: String(format: "₹%.0f", trip.fuelCost), unit: "", accent: CSTheme.textPrimary)
                }
            }
        }
        .padding(14)
        .csCard()
    }
}
