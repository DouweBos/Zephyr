// Views/ProgressScreen.swift
// Zephyr
//
// Progress: the level and its achievements, fitness and form, the power curve, rider profile and eFTP, weekly load,
// totals, time in zones, records, the ride gallery and recent activities.

import Charts
import SwiftUI
import ZephyrKit

struct ProgressScreen: View {
    @Environment(AppSession.self) private var app
    @State private var range = 90
    @State private var gallery: [PastRideStill] = []

    private var training: TrainingStore { app.training }

    var body: some View {
        NavigationStack {
            WideColumnsReader(minWidth: 1000) { wide in
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                        header
                        if training.activities.isEmpty {
                            EmptyStateView(systemImage: "chart.xyaxis.line", title: "No rides yet",
                                           subtitle: "Connect Strava, Garmin or Zwift, or ride indoors, and your progress builds here.",
                                           actionTitle: "Import rides", action: { app.perform(.importActivities) })
                                .card()
                        } else if wide {
                            // A wide iPad: fitness and power on the left, the load, totals and rides on the right.
                            HStack(alignment: .top, spacing: Theme.Spacing.lg) {
                                LazyVStack(alignment: .leading, spacing: Theme.Spacing.lg) { fitnessCards }
                                LazyVStack(alignment: .leading, spacing: Theme.Spacing.lg) { loadCards }
                            }
                        } else {
                            LazyVStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                                fitnessCards
                                loadCards
                            }
                        }
                    }
                    .padding(Theme.Spacing.lg)
                    .frame(maxWidth: wide ? 1400 : 820)
                    .frame(maxWidth: .infinity)
                }
            }
            .background(Theme.background)
            .task(id: training.activities.count) {
                gallery = PastRideStill.load(from: app.galleryStore, activities: Set(training.activities.map(\.id)))
            }
            .navigationTitle("Progress")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    AskClaudeButton(link: .screen("progress"), question: "How's my fitness trending?", title: "Ask Claude About Fitness")
                }
            }
        }
    }

    @ViewBuilder private var header: some View {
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
        if training.isOffline, let refreshed = training.refreshedAt {
            Label("Updated \(refreshed.formatted(.relative(presentation: .named)))", systemImage: "clock")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    @ViewBuilder private var fitnessCards: some View {
        FitnessChart(points: Array(training.fitnessSeries.suffix(range)), forecast: training.fitnessForecast)
        PowerCurveChart(recent: training.powerCurve90, allTime: training.powerCurveAllTime,
                        estimate: training.estimate)
        RiderProfileCard(profile: training.riderProfile, trainsLimiter: training.trainsLimiter,
                         limiterEnded: training.limiterEnded, onTrainLimiter: { on in Task { await training.setTrainsLimiter(on) } })
            .plannerAction(training.canPlan)
        FTPHistoryCard(history: training.ftpHistory(weeks: max(range / 7, 6)), current: training.ftp,
                       isOverride: training.profile.ftpOverride != nil, prediction: training.ftpPrediction)
    }

    @ViewBuilder private var loadCards: some View {
        WeeklyLoadCard(weeks: training.weeklyLoad())
        TotalsCard(totals: { training.totals(days: $0) }, streak: training.weekStreak)
        TimeInZonesCard(seconds: training.timeInZones, heartRate: training.heartRateTimeInZones)
        RecordsCard(records: training.records)
        if let strength = training.strengthProgress, !strength.recent.isEmpty {
            StrengthProgressCard(answer: strength)
        }
        if !gallery.isEmpty { ProgressGalleryCard(stills: gallery) }
        ActivityList(title: "Recent", activities: Array(training.activities.suffix(8).reversed()),
                     onDelete: { activity in Task { await app.deleteActivity(activity) } },
                     footer: { NavigationLink("All activities") { AllActivitiesView() } })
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
