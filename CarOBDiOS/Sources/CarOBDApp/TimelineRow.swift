import SwiftUI
import CarOBDCore

struct TimelineRow: View {
    let label: String
    let title: String
    let coordinates: String?
    let time: Date
    let icon: String
    let color: Color

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(CSTheme.textFont(size: 16, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(label)
                        .font(CSTheme.textFont(size: 11, weight: .medium))
                        .foregroundColor(CSTheme.textSecondary)
                    Spacer()
                    Text(time, style: .time)
                        .font(CSTheme.textFont(size: 11, weight: .regular))
                        .monospacedDigit()
                        .foregroundColor(CSTheme.textSecondary)
                }
                Text(title)
                    .font(CSTheme.textFont(size: 14.5, weight: .semibold))
                    .foregroundColor(CSTheme.textPrimary)
                    .lineLimit(2)
                if let coordinates, !coordinates.isEmpty {
                    Text(coordinates)
                        .font(CSTheme.textFont(size: 11.5, weight: .regular))
                        .monospacedDigit()
                        .foregroundColor(CSTheme.textSecondary)
                }
            }
        }
    }
}
