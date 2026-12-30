// Views/SessionRideDetail.swift
// Zephyr
//
// A planned ride in session detail: where it's ridden, its shape and steps as the rider rides them, and the outdoor forecast.

import SwiftUI
import ZephyrKit

struct SessionRideDetail: View {
    @Environment(AppSession.self) private var app
    let session: PlannedSession
    let template: WorkoutTemplate
    let variant: RideVariant

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            if session.status == .planned {
                Picker("Where", selection: Binding(
                    get: { variant },
                    set: { variant in Task { await app.training.setVariant(variant, for: session) } }
                )) {
                    ForEach(RideVariant.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                .pickerStyle(.segmented)
                .plannerAction(app.training.canPlan)
                .accessibilityLabel("Indoor or outdoor")
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                WorkoutProfileView(steps: ridden.steps(for: variant), height: 96)
                StepList(steps: ridden.steps(for: variant), ftp: app.training.ftp)
                if template.offersMaxSustainableEffort, session.status == .planned {
                    Divider()
                    maxSustainable
                }
            }
            .card()
            if variant == .outdoor {
                outdoor
            }
        }
    }

    private var ridden: WorkoutTemplate { app.training.profile.asRidden(template) }

    private var maxSustainable: some View {
        Toggle(isOn: Binding(
            get: { app.training.profile.ridesAtMaxSustainableEffort(template) },
            set: { on in Task { await app.training.setMaxSustainableEffort(on, for: template) } }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Ride reps at maximal sustainable effort").font(.subheadline)
                Text("By feel with the trainer released, the watts only a guide. Kept for every \(template.name) session.")
                    .font(.caption).foregroundStyle(Theme.textSecondary)
            }
        }
        .accessibilityLabel("Ride reps at maximal sustainable effort")
    }

    private var outdoor: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Label("Where to ride it", systemImage: "map").font(.cardTitle)
            Text(template.category.outdoorCue).font(.subheadline).foregroundStyle(Theme.textSecondary)
            if let verdict = app.weather.verdict(for: session, thresholds: app.training.profile.weather), let hour = verdict.headline {
                Divider()
                HStack {
                    Image(systemName: hour.symbol).foregroundStyle(verdict.passes ? Theme.success : Theme.warning)
                    Text(verdict.passes
                         ? "\(hour.condition), \(Int(hour.temperatureC.rounded()))°"
                         : verdict.issues.map(\.title).joined(separator: " · "))
                        .font(.subheadline)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .card()
    }
}

private struct StepList: View {
    let steps: [WorkoutStep]
    let ftp: Double

    var body: some View {
        VStack(spacing: 6) {
            ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                HStack {
                    RoundedRectangle(cornerRadius: 2).fill(Theme.zone(step.target)).frame(width: 4, height: 18)
                    Text(label(step)).font(.subheadline).foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text(Format.clock(step.durationSec)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
                    Text(watts(step)).font(.monoCaption).frame(minWidth: 84, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func label(_ step: WorkoutStep) -> String {
        let base = switch step.kind {
        case .warmup: "Warm-up"
        case .cooldown: "Cool-down"
        case .ramp: "Ramp"
        case .recovery: "Recover"
        case .interval: step.maxSustainable ? "Max sustainable" : "Interval"
        case .steady: "Steady"
        }
        return step.cadence.map { "\(base) · \($0) rpm" } ?? base
    }

    private func watts(_ step: WorkoutStep) -> String {
        let low = Int((step.powerLow * ftp).rounded()), high = Int((step.powerHigh * ftp).rounded())
        let watts = low == high ? "\(low) W" : "\(low)–\(high) W"
        return step.maxSustainable ? "~\(watts)" : watts
    }
}
