// Components/CompletedActivityCard.swift
// Zephyr
//
// A done session's activity: its name and numbers, in the session's detail and under today's card.

import SwiftUI
import ZephyrKit

struct CompletedActivityCard: View {
    let activity: Activity

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Label("Done: \(activity.name)", systemImage: "checkmark.circle.fill")
                .font(.cardTitle)
                .foregroundStyle(Theme.success)
            ActivityNumbers(activity: activity)
        }
        .card()
    }
}

/// Time, load, and the power, distance and heart rate the activity has.
struct ActivityNumbers: View {
    let activity: Activity

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.xl) { tiles }
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) { tiles }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var tiles: some View {
        MetricTile(label: "Time", value: Format.minutes((activity.movingSec ?? activity.durationSec) / 60))
        MetricTile(label: "Load", value: Format.tss(activity.tss ?? 0))
        if let np = activity.normalizedPower ?? activity.avgPower { MetricTile(label: "NP", value: Format.watts(np)) }
        if let km = activity.distanceM.map({ $0 / 1000 }), km >= 0.1, activity.sport == .ride {
            MetricTile(label: "Distance", value: "\(km.formatted(.number.precision(.fractionLength(1)))) km")
        }
        if let hr = activity.avgHeartRate { MetricTile(label: "HR", value: "\(Int(hr))") }
    }
}

#Preview("Completed activity") {
    let app = AppSession.preview()
    VStack {
        if let ride = app.training.activities.last(where: { $0.sport.isRide }) { CompletedActivityCard(activity: ride) }
    }
    .padding()
    .background(Theme.background)
}
