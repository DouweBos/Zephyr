// Views/AllActivitiesView.swift
// Zephyr
//
// Every activity, newest first, grouped by month with its totals.

import SwiftUI
import ZephyrKit

struct AllActivitiesView: View {
    @Environment(AppSession.self) private var app

    private var months: [(start: Date, activities: [Activity])] {
        let calendar = Calendar.training
        let grouped = Dictionary(grouping: app.training.activities) {
            calendar.date(from: calendar.dateComponents([.year, .month], from: $0.startDate)) ?? $0.startDate
        }
        return grouped.map { ($0.key, $0.value.sorted { $0.startDate > $1.startDate }) }.sorted { $0.start > $1.start }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                if app.training.activities.isEmpty {
                    EmptyStateView(systemImage: "list.bullet", title: "No activities yet",
                                   subtitle: "Rides and strength sessions from every source show up here.")
                        .card()
                }
                ForEach(months, id: \.start) { month in
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        SectionHeader(title: month.start.formatted(.dateTime.month(.wide).year()), detail: summary(month.activities))
                        ActivityList(activities: month.activities, onDelete: { activity in Task { await app.deleteActivity(activity) } })
                    }
                }
            }
            .padding(Theme.Spacing.lg)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle("All activities")
    }

    private func summary(_ activities: [Activity]) -> String {
        let seconds = activities.reduce(0) { $0 + ($1.movingSec ?? $1.durationSec) }
        let tss = activities.reduce(0) { $0 + ($1.tss ?? 0) }
        return "\(activities.count) · \(Format.minutes(seconds / 60)) · \(Format.tss(tss))"
    }
}

#Preview("All activities") {
    NavigationStack { AllActivitiesView() }.environment(AppSession.preview())
}
