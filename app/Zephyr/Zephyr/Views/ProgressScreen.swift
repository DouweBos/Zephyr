// Views/ProgressScreen.swift
// Zephyr
//
// Progress: the level and its achievements, fitness and form, the power curve and eFTP, weekly load, totals, time in
// zones, records and recent activities.

import Charts
import SwiftUI
import ZephyrKit

struct ProgressScreen: View {
    @Environment(AppSession.self) private var app
    @State private var range = 90

    private var training: TrainingStore { app.training }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    NavigationLink { AchievementsView() } label: {
                        LevelCard(progression: training.progression, opensAchievements: true)
                    }
                    .buttonStyle(.plain)
                    Picker("Range", selection: $range) {
                        Text("6 weeks").tag(42)
                        Text("3 months").tag(90)
                        Text("6 months").tag(180)
                    }
                    .pickerStyle(.segmented)
                    if training.activities.isEmpty {
                        EmptyStateView(systemImage: "chart.xyaxis.line", title: "No rides yet",
                                       subtitle: "Connect Strava, Garmin or Zwift, or ride indoors, and your progress builds here.",
                                       actionTitle: "Import rides", action: { app.perform(.importActivities) })
                            .card()
                    } else {
                        FitnessChart(points: Array(training.fitnessSeries.suffix(range)), forecast: training.fitnessForecast)
                        PowerCurveChart(recent: training.powerCurve90, allTime: training.powerCurveAllTime,
                                        estimate: training.estimate)
                        FTPHistoryCard(history: training.ftpHistory(weeks: max(range / 7, 6)), current: training.ftp,
                                       isOverride: training.profile.ftpOverride != nil)
                        WeeklyLoadCard(weeks: training.weeklyLoad())
                        TotalsCard(totals: { training.totals(days: $0) }, streak: training.weekStreak)
                        TimeInZonesCard(seconds: training.timeInZones(days: 28))
                        RecordsCard(records: training.records())
                        ActivityList(title: "Recent", activities: Array(training.activities.suffix(8).reversed()),
                                     onDelete: { app.deleteActivity($0) },
                                     footer: { NavigationLink("All activities") { AllActivitiesView() } })
                    }
                }
                .padding(Theme.Spacing.lg)
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .navigationTitle("Progress")
        }
    }
}

private struct FTPHistoryCard: View {
    let history: [(Date, Double)]
    let current: Double
    let isOverride: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(alignment: .firstTextBaseline) {
                Text("eFTP").font(.cardTitle)
                Spacer()
                Text("\(Int(current.rounded())) W\(isOverride ? " (set by you)" : "")").font(.metricSmall)
            }
            Chart(history, id: \.0) { date, watts in
                LineMark(x: .value("Week", date), y: .value("eFTP", watts))
                    .foregroundStyle(Theme.accent)
                    .interpolationMethod(.stepEnd)
                PointMark(x: .value("Week", date), y: .value("eFTP", watts))
                    .foregroundStyle(Theme.accent)
                    .symbolSize(18)
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(height: 140)
            .accessibilityLabel("Estimated FTP by week")
            Text("Estimated from your best efforts between 3 and 20 minutes over the last 90 days.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .card()
    }
}

private struct WeeklyLoadCard: View {
    let weeks: [WeeklyLoad]

    @ChartContentBuilder
    private func bars(_ week: WeeklyLoad) -> some ChartContent {
        let planned: Double = week.planned
        let done: Double = week.done
        BarMark(x: .value("Week", week.start, unit: .weekOfYear), y: .value("Planned", planned))
            .foregroundStyle(Theme.subtleFill)
        BarMark(x: .value("Week", week.start, unit: .weekOfYear), y: .value("Done", done), width: .ratio(0.5))
            .foregroundStyle(Theme.accent)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Weekly load").font(.cardTitle)
            Chart(weeks) { week in bars(week) }
            .frame(height: 160)
            .accessibilityLabel("Weekly load, done against planned")
            HStack(spacing: Theme.Spacing.lg) {
                LegendDot(color: Theme.accent, label: "Done")
                LegendDot(color: Theme.subtleFill, label: "Planned")
            }
        }
        .card()
    }
}

#Preview("Progress") {
    ProgressScreen().environment(AppSession.preview())
}
