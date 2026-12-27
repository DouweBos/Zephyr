// Components/ComplianceSummaryView.swift
// Zephyr
//
// How a finished ride followed its workout: intervals hit, load against plan, and one bar per work interval.

import SwiftUI
import ZephyrKit

struct ComplianceSummaryView: View {
    let compliance: WorkoutCompliance

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.xl) {
                if !compliance.intervals.isEmpty {
                    MetricTile(label: "Intervals hit", value: "\(compliance.hit) of \(compliance.intervals.count)",
                               color: compliance.hit == compliance.intervals.count ? Theme.success : Theme.warning)
                }
                if let ratio = compliance.loadRatio {
                    MetricTile(label: "Load vs plan", value: "\(Int((ratio * 100).rounded()))%",
                               color: compliance.isLoadAsPlanned ? Theme.success : Theme.warning)
                }
            }
            if !compliance.intervals.isEmpty {
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(compliance.intervals, id: \.index) { interval in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(interval.isHit ? Theme.success : Theme.warning)
                            .frame(width: 10, height: max(4, 28 * min(interval.ratio, 1.3) / 1.3))
                    }
                }
                .frame(height: 28, alignment: .bottom)
                .accessibilityElement()
                .accessibilityLabel(accessibilityText)
            }
        }
    }

    private var accessibilityText: String {
        compliance.intervals.enumerated()
            .map { "Interval \($0.offset + 1): \(Int(($0.element.ratio * 100).rounded())) percent of target" }
            .joined(separator: ", ")
    }
}

#Preview("Compliance summary") {
    let intervals = [1.02, 0.98, 1.0, 0.96, 0.84].enumerated().map { index, ratio in
        WorkoutCompliance.Interval(index: index * 2 + 1, seconds: 240, averageWatts: 300 * ratio, targetWatts: 300, allOut: false)
    }
    return ComplianceSummaryView(compliance: WorkoutCompliance(intervals: intervals, loadRatio: 0.94))
        .padding()
        .background(Theme.background)
}
