// Components/FormCard.swift
// Zephyr
//
// Fitness, fatigue and form at a glance, with what today's form means.

import SwiftUI
import ZephyrKit

struct FormCard: View {
    let point: FitnessPoint?
    let ftp: Double
    let weightKg: Double

    private var state: FormState { FormState(form: point?.form ?? 0) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(alignment: .firstTextBaseline) {
                Text(state.title)
                    .font(.cardTitle)
                    .foregroundStyle(color)
                Spacer()
                Text("Form \(signed(point?.form ?? 0))")
                    .font(.monoCaption)
                    .foregroundStyle(Theme.textSecondary)
            }
            Text(state.advice)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits {
                HStack(spacing: Theme.Spacing.lg) { metrics }
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) { metrics }
            }
        }
        .card()
    }

    @ViewBuilder private var metrics: some View {
        MetricTile(label: "Fitness", value: "\(Int((point?.fitness ?? 0).rounded()))", color: Theme.accent)
        MetricTile(label: "Fatigue", value: "\(Int((point?.fatigue ?? 0).rounded()))", color: Theme.fatigue)
        MetricTile(label: "eFTP", value: "\(Int(ftp.rounded())) W", color: Theme.textPrimary)
        MetricTile(label: "W/kg", value: String(format: "%.1f", ftp / max(weightKg, 1)), color: Theme.textPrimary)
    }

    private var color: Color { state.color }

    private func signed(_ value: Double) -> String {
        let rounded = Int(value.rounded())
        return rounded > 0 ? "+\(rounded)" : "\(rounded)"
    }
}

extension FormState {
    /// The form band's colour, as the Form card shows it.
    var color: Color {
        switch self {
        case .fresh: Theme.success
        case .neutral: Theme.textPrimary
        case .productive: Theme.form
        case .overreaching: Theme.danger
        }
    }
}

struct MetricTile: View {
    let label: String
    let value: String
    var color: Color = Theme.textPrimary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased())
                .font(.sectionLabel)
                .foregroundStyle(Theme.textSecondary)
            Text(value)
                .font(.metricSmall)
                .foregroundStyle(color)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("Form card") {
    let app = AppSession.preview()
    VStack {
        FormCard(point: app.training.today, ftp: app.training.ftp, weightKg: 72)
        FormCard(point: nil, ftp: 200, weightKg: 72)
    }
    .padding()
    .background(Theme.background)
}
