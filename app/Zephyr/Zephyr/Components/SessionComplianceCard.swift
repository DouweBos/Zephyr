// Components/SessionComplianceCard.swift
// Zephyr
//
// How a ridden session followed its plan: compliance, load planned against done, what the week does about it,
// and each work interval's target against the power ridden.

import SwiftUI
import ZephyrKit

struct SessionComplianceCard: View {
    let compliance: WorkoutCompliance
    let verdict: SessionReview.Verdict

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("How it went").font(.cardTitle)
            HStack(spacing: Theme.Spacing.xl) {
                if let score = compliance.score {
                    MetricTile(label: "Compliance", value: "\(Int((score * 100).rounded()))%",
                               color: score >= WorkoutCompliance.band.lowerBound ? Theme.success : Theme.warning)
                }
                if let planned = compliance.plannedTSS { MetricTile(label: "Load planned", value: Format.tss(planned)) }
                if let actual = compliance.actualTSS {
                    MetricTile(label: "Load done", value: Format.tss(actual),
                               color: compliance.isLoadAsPlanned ? Theme.textPrimary : Theme.warning)
                }
            }
            Label(verdictText, systemImage: verdictSymbol)
                .font(.subheadline)
                .foregroundStyle(verdict == .asPlanned ? Theme.textSecondary : Theme.warning)
            if !compliance.intervals.isEmpty {
                VStack(spacing: Theme.Spacing.xs) {
                    ForEach(Array(compliance.intervals.enumerated()), id: \.element.index) { number, interval in
                        row(number + 1, interval)
                    }
                }
            }
        }
        .card()
    }

    private func row(_ number: Int, _ interval: WorkoutCompliance.Interval) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: interval.isHit ? "checkmark.circle.fill" : "exclamationmark.circle")
                .foregroundStyle(interval.isHit ? Theme.success : Theme.warning)
            Text("Interval \(number)").font(.subheadline)
            Text(Format.clock(interval.seconds)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(interval.allOut ? "All out" : Format.watts(interval.targetWatts))
                .font(.monoCaption).foregroundStyle(Theme.textSecondary)
            Image(systemName: "arrow.right").font(.caption2).foregroundStyle(Theme.textSecondary)
            Text(Format.watts(interval.averageWatts)).font(.monoCaption).frame(minWidth: 56, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Interval \(number), \(interval.isHit ? "on target" : "off target")")
        .accessibilityValue(interval.allOut
            ? "\(Int(interval.averageWatts.rounded())) watts, all out"
            : "Target \(Int(interval.targetWatts.rounded())) watts, ridden \(Int(interval.averageWatts.rounded())) watts")
    }

    private var verdictText: String {
        switch verdict {
        case .asPlanned: "The week carries on as planned."
        case .overdone: "Much harder than planned: the next days ease to recover."
        case .cutShort: "Under half its load: the week looks for a day to ride it again."
        }
    }

    private var verdictSymbol: String {
        switch verdict {
        case .asPlanned: "calendar"
        case .overdone: "bed.double"
        case .cutShort: "arrow.uturn.forward"
        }
    }
}

extension WorkoutCompliance {
    /// A threshold session ridden close to plan, its last interval faded: for previews and snapshots.
    static var preview: WorkoutCompliance {
        let intervals = [1.02, 0.98, 1.0, 0.96, 0.84].enumerated().map { index, ratio in
            Interval(index: index * 2 + 1, seconds: 480, averageWatts: 280 * ratio, targetWatts: 280, allOut: false)
        }
        return WorkoutCompliance(intervals: intervals, loadRatio: 0.94, plannedTSS: 82, actualTSS: 77,
                                 timeInZone: [1: 600, 2: 900, 3: 300, 4: 1900, 5: 120])
    }
}

#Preview("Session compliance") {
    ScrollView {
        VStack(spacing: Theme.Spacing.lg) {
            SessionComplianceCard(compliance: .preview, verdict: .asPlanned)
            SessionComplianceCard(compliance: .preview, verdict: .cutShort)
            TimeInZonesCard(seconds: WorkoutCompliance.preview.timeInZone, period: "This workout")
        }
        .padding()
    }
    .background(Theme.background)
}
