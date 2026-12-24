// Components/BlockProgressCard.swift
// Zephyr
//
// Where the rider is in the block: the fitness trend, this week's load done, the week of the cycle and load to go.

import SwiftUI
import ZephyrKit

struct BlockProgressCard: View {
    let week: TrainingWeek?
    let activities: [Activity]
    let trend: FitnessTrend?

    var body: some View {
        if let week {
            let done = activities.filter { week.contains($0.startDate) }.reduce(0) { $0 + ($1.tss ?? 0) }
            let planned = max(week.plannedTSS, 1)
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(trend?.headline ?? "Building your fitness").font(.cardTitle)
                        Text(detail).font(.caption).foregroundStyle(Theme.textSecondary)
                    }
                }
                HStack(spacing: Theme.Spacing.md) {
                    StatRing(label: "Week load", value: "\(Int((done / planned * 100).rounded()))%", progress: done / planned)
                    StatRing(label: "\(week.phase.title) week", value: "\(week.weekInCycle)/4",
                             progress: Double(week.weekInCycle) / 4, color: Theme.info)
                    StatRing(label: "TSS to go", value: "\(Int(max(planned - done, 0).rounded()))",
                             progress: max(planned - done, 0) / planned, color: Theme.form)
                }
            }
            .card()
        }
    }

    private var symbol: String {
        switch trend?.direction {
        case .improving: "arrow.up.right"
        case .dropping: "arrow.down.right"
        default: "arrow.right"
        }
    }

    private var color: Color {
        switch trend?.direction {
        case .improving: Theme.success
        case .dropping: Theme.warning
        default: Theme.textSecondary
        }
    }

    private var detail: String {
        guard let trend else { return "A few more weeks of rides and the trend shows here." }
        let points = Int(abs(trend.change).rounded())
        return switch trend.direction {
        case .improving: "Up \(points) fitness points in four weeks."
        case .dropping: "Down \(points) fitness points in four weeks."
        case .holding: "Within a couple of points of four weeks ago."
        }
    }
}

#Preview("Block progress") {
    let app = AppSession.preview()
    BlockProgressCard(week: app.training.currentWeek, activities: app.training.activities, trend: app.training.fitnessTrend)
        .padding()
        .background(Theme.background)
}
