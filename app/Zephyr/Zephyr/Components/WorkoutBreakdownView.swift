// Components/WorkoutBreakdownView.swift
// Zephyr
//
// A workout step by step before riding it: repeats folded, each step with its zone, feel, watts and heart rate.

import SwiftUI
import ZephyrKit

struct WorkoutBreakdownView: View {
    enum Units: String, CaseIterable, Identifiable {
        case watts = "Watts / HR", percent = "% of FTP"
        var id: String { rawValue }
    }

    let breakdown: WorkoutBreakdown
    /// nil when the rider's numbers aren't known (signed out): targets read as % of FTP.
    let ftp: Double?
    let thresholdHeartRate: Double?
    var units: Units = .watts

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            ForEach(Array(breakdown.blocks.enumerated()), id: \.offset) { _, block in
                if block.repeats > 1 {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        Text("\(block.repeats) ×")
                            .font(.sectionLabel)
                            .foregroundStyle(Theme.textSecondary)
                            .accessibilityLabel("Repeat \(block.repeats) times")
                        ForEach(Array(block.steps.enumerated()), id: \.offset) { _, step in row(step) }
                    }
                    .padding(Theme.Spacing.sm)
                    .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
                } else {
                    ForEach(Array(block.steps.enumerated()), id: \.offset) { _, step in row(step) }
                }
            }
        }
    }

    private func row(_ step: WorkoutBreakdown.Step) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Theme.zone(index: step.zone.index))
                .frame(width: 4)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title(step)).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text(Format.clock(step.durationSec)).font(.metricSmall).foregroundStyle(Theme.textPrimary)
                }
                Text(details(step)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func title(_ step: WorkoutBreakdown.Step) -> String {
        switch step.kind {
        case .warmup: "Warm-up"
        case .cooldown: "Cool-down"
        case .ramp: "Ramp"
        case .recovery: "Recover"
        case .steady, .interval: step.allOut ? "All out" : step.freeRide ? "Free ride" : step.zone.name
        }
    }

    private func details(_ step: WorkoutBreakdown.Step) -> String {
        var parts = ["RPE \(range(step.rpe))"]
        if step.allOut {
            parts.append("Maximal, trainer released")
        } else if step.freeRide {
            parts.append("As you like, trainer released")
        } else if units == .watts, let ftp, let watts = step.watts(ftp: ftp) {
            parts.append("\(range(watts)) W")
        } else {
            let low = Int((min(step.powerLow, step.powerHigh) * 100).rounded())
            let high = Int((max(step.powerLow, step.powerHigh) * 100).rounded())
            parts.append("\(range(low...high))% FTP")
        }
        if units == .watts, let thresholdHeartRate, let beats = step.beats(threshold: thresholdHeartRate) {
            parts.append("\(range(beats)) bpm")
        }
        if let cadence = step.cadence { parts.append("\(cadence) rpm") }
        return parts.joined(separator: " · ")
    }

    private func range(_ range: ClosedRange<Int>) -> String {
        range.lowerBound == range.upperBound ? "\(range.lowerBound)" : "\(range.lowerBound)–\(range.upperBound)"
    }
}

#Preview("Workout breakdown") {
    ScrollView {
        WorkoutBreakdownView(breakdown: WorkoutBreakdown(template: WorkoutLibrary.templates(in: .vo2max)[0]),
                             ftp: 250, thresholdHeartRate: 172)
            .card()
            .padding()
    }
    .background(Theme.background)
    .environment(AppSession.preview())
}
