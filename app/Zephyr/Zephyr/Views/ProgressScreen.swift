// Views/ProgressScreen.swift
// Zephyr
//
// Progress: fitness and form, the power curve and eFTP, weekly load, and recent activities.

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
                        FitnessChart(points: Array(training.fitnessSeries.suffix(range)))
                        PowerCurveChart(recent: training.powerCurve90, allTime: training.powerCurveAllTime,
                                        estimate: training.estimate)
                        FTPHistoryCard(history: training.ftpHistory(weeks: max(range / 7, 6)), current: training.ftp,
                                       isOverride: training.profile.ftpOverride != nil)
                        WeeklyLoadCard(weeks: training.weeklyLoad())
                        RecentActivities(activities: Array(training.activities.suffix(8).reversed())) { app.deleteActivity($0) }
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

private struct RecentActivities: View {
    let activities: [Activity]
    let onDelete: (Activity) -> Void
    @State private var pendingDelete: Activity?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            SectionHeader(title: "Recent")
            VStack(spacing: 0) {
                ForEach(activities) { activity in
                    ActivityRow(activity: activity)
                        .contentShape(Rectangle())
                        .contextMenu {
                            Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = activity }
                        }
                        .accessibilityAction(named: "Delete") { pendingDelete = activity }
                    if activity.id != activities.last?.id { Divider().padding(.leading, 56) }
                }
            }
            .panel()
        }
        .confirmationDialog(pendingDelete.map { "Delete \($0.name)?" } ?? "", isPresented: isConfirming, titleVisibility: .visible,
                            presenting: pendingDelete) { activity in
            Button("Delete", role: .destructive) { onDelete(activity) }
        } message: { _ in
            Text("It's removed from your history and load on all your devices. Strava, Garmin and Zwift keep their copy.")
        }
    }

    private var isConfirming: Binding<Bool> {
        Binding { pendingDelete != nil } set: { if !$0 { pendingDelete = nil } }
    }
}

private struct ActivityRow: View {
    let activity: Activity

    private var isStrength: Bool { activity.sport == .strength }
    private var subtitle: String {
        "\(activity.startDate.formatted(.dateTime.weekday().day().month())) · \(activity.source.title)"
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: isStrength ? "figure.strengthtraining.traditional" : "bicycle")
                .foregroundStyle(isStrength ? Theme.info : Theme.accent)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(activity.name).font(.rowTitle)
                Text(subtitle).font(.caption).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Format.tss(activity.tss ?? 0)).font(.monoCaption)
                Text(Format.minutes(activity.durationSec / 60)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(Theme.Spacing.md)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Progress") {
    ProgressScreen().environment(AppSession.preview())
}
