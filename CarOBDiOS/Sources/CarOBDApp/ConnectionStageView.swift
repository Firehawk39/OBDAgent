import SwiftUI
import CarOBDCore

/// Compact, deterministic connect checklist.
///
/// Stage transitions are driven by `ConnectionStage` in the view model, so this
/// view never invents ordering or progress. Only the checkmark/spinner swaps
/// briefly; no numbers count up and no repeating shimmer is used.
struct ConnectionStageView: View {
    @Environment(\.carobdThemeStamp) private var themeStamp
    let stage: ConnectionStage
    var compact: Bool = false

    private var stepSpacing: CGFloat { compact ? 5 : 7 }

    var body: some View {
        VStack(alignment: .leading, spacing: stepSpacing) {
            if stage.isInProgress {
                ProgressView(value: stage.progress)
                    .accentColor(csAccentColor(for: themeStamp))
                    .scaleEffect(x: 1, y: compact ? 0.7 : 0.85, anchor: .center)
            }

            ForEach(ConnectionStep.allCases, id: \.rawValue) { step in
                row(for: step)
            }

            if !stage.title.isEmpty && (stage.isInProgress || stage.isFailure || stage.isRelinking) {
                Text(stage.title)
                    .font(CSTheme.textFont(size: compact ? 10.5 : 11.5, weight: .medium))
                    .foregroundColor(stage.isFailure ? CSTheme.disconnectRed : CSTheme.textSecondary)
                    .lineLimit(1)
            }
            if !stage.detail.isEmpty {
                Text(stage.detail)
                    .font(CSTheme.textFont(size: compact ? 10 : 11))
                    .foregroundColor(CSTheme.textSecondary)
                    .lineLimit(2)
            }
        }
        .animation(.easeOut(duration: 0.15), value: stage)
    }

    @ViewBuilder
    private func row(for step: ConnectionStep) -> some View {
        let state = stage.state(for: step)
        HStack(spacing: 6) {
            icon(for: state)
                .frame(width: compact ? 12 : 14, height: compact ? 12 : 14)
            Text(step.title)
                .font(CSTheme.textFont(size: compact ? 11 : 12, weight: state == .current ? .bold : .medium))
                .foregroundColor(textColor(for: state))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func icon(for state: ConnectionStepState) -> some View {
        switch state {
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(CSTheme.textFont(size: compact ? 10 : 12, weight: .bold))
                .foregroundColor(CSTheme.connectGreen)
        case .current:
            ProgressView()
                .scaleEffect(compact ? 0.5 : 0.6)
        case .pending:
            Circle()
                .stroke(CSTheme.textSecondary.opacity(0.4), lineWidth: 1)
                .padding(2)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .font(CSTheme.textFont(size: compact ? 10 : 12, weight: .bold))
                .foregroundColor(CSTheme.disconnectRed)
        }
    }

    private func textColor(for state: ConnectionStepState) -> Color {
        switch state {
        case .done: return CSTheme.textPrimary
        case .current: return CSTheme.textPrimary
        case .pending: return CSTheme.textSecondary.opacity(0.7)
        case .failed: return CSTheme.disconnectRed
        }
    }
}
