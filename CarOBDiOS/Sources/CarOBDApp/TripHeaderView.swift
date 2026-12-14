import SwiftUI
import CarOBDCore

struct TripHeaderView: View {
    let trip: TripRecord
    
    var body: some View {
        HStack(spacing: 0) {
            tripHeaderMetric(icon: "point.topleft.down.curvedto.point.bottomright.up", value: "\(trip.routePoints.count)", label: "Waypoints")
            Divider().frame(height: 30).background(CSTheme.border)
            tripHeaderMetric(icon: "scope", value: "± 5 m", label: "Precision")
            Divider().frame(height: 30).background(CSTheme.border)
            tripHeaderMetric(icon: "location.fill", value: "Auto", label: "Detection")
        }
        .padding(.vertical, 10)
        .csCard()
    }
    
    private func tripHeaderMetric(icon: String, value: String, label: String) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(CSTheme.textFont(size: 11, weight: .regular))
                    .foregroundColor(CSTheme.textSecondary)
                Text(value)
                    .font(CSTheme.headFont(size: 13, weight: .bold))
                    .foregroundColor(CSTheme.textPrimary)
            }
            Text(label)
                .font(CSTheme.textFont(size: 10.5, weight: .regular))
                .foregroundColor(CSTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }
}
