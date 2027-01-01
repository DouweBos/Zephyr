// Views/TodayView.swift
// Zephyr
//
// Today: readiness, the workout to do, what the weather means for the next days, the block, form, the level, what's coming and what's done.

import SwiftUI
import ZephyrKit

struct TodayView: View {
    @Environment(AppSession.self) private var app
    @Namespace private var zoom
    @State private var showsHealth = false
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif

    private var training: TrainingStore { app.training }

    /// The Health chips: the iPhone's Health page over Today, the Mac's Settings window at Health.
    private func showHealthSettings() {
        #if os(macOS)
        app.showHealthSettings()
        openSettings()
        #else
        showsHealth = true
        #endif
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    header
                    if training.isOffline { NeedsConnectionNote { Task { await training.refresh() } } }
                    if !training.lastChanges.isEmpty { changesBanner }
                    ReadinessCard(readiness: training.readiness, feeling: training.todaysFeeling,
                                  onCheckIn: { feeling in Task { await app.checkIn(feeling) } },
                                  soreness: training.todaysSoreness, onSoreness: { soreness in Task { await app.recordSoreness(soreness) } },
                                  onOpenHealth: healthLink, spell: training.ongoingBreak,
                                  onBreak: { reason in Task { await app.startBreak(reason) } },
                                  onBack: { Task { await app.endBreak() } }, canPlan: training.canPlan, onHealth: showHealthSettings)
                    SectionHeader(title: "Today's workout")
                    if let bias = training.activeBias {
                        NavigationLink { ShapeTrainingView() } label: { ActiveNudgeLine(bias: bias) }
                            .buttonStyle(.plain)
                    }
                    todaySection
                    TodayEventsCard()
                    #if os(iOS)
                    TodayChallengesCard()
                    #endif
                    weatherSection
                    BlockProgressCard(week: training.currentWeek, activities: training.activities, trend: training.fitnessTrend,
                                      milestone: training.nextMilestone)
                    WeekProgressCard(week: training.currentWeek, activities: training.activities,
                                     restDays: Set(Weekday.allCases.filter { training.profile.minutes(on: $0) == 0 }))
                    FormCard(point: training.today, ftp: training.ftp, weightKg: training.profile.weightKg)
                    NavigationLink { AchievementsView() } label: {
                        LevelCard(progression: training.progression, opensAchievements: true)
                    }
                    .buttonStyle(.plain)
                    upcomingSection
                    recentSection
                    tiredButton
                }
                .padding(Theme.Spacing.lg)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .navigationTitle("Today")
            .refreshable { await app.handle(.syncNow) }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { app.perform(.importActivities) } label: {
                        Label("Import rides", systemImage: "arrow.down.circle")
                    }
                    .disabled(app.connections.isImporting)
                }
            }
            .sessionDestination(for: .today, namespace: zoom)
            .navigationDestination(isPresented: $showsHealth) { HealthSettingsPage() }
        }
    }

    /// Only the iPhone reads Health; with it off, the readiness card links to its settings.
    private var healthLink: (() -> Void)? {
        #if os(iOS)
        guard app.health.offersOptIn else { return nil }
        return { showsHealth = true }
        #else
        return nil
        #endif
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)).uppercased())
                .font(.sectionLabel)
                .foregroundStyle(Theme.textSecondary)
            if let week = training.currentWeek {
                Text("\(week.phase.title) week \(week.weekInCycle) of 4")
                    .font(.pageTitle)
                    .foregroundStyle(Theme.textPrimary)
                Text(week.phase.summary(withStrength: training.profile.plansStrength))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var changesBanner: some View {
        Banner(symbol: "arrow.triangle.2.circlepath",
               message: training.lastChanges.joined(separator: "\n"),
               tone: .positive,
               onDismiss: { training.dismissChanges() })
    }

    @ViewBuilder private var todaySection: some View {
        let sessions = training.todaysSessions
        if sessions.isEmpty {
            EmptyStateView(systemImage: "bed.double", title: "Rest day",
                           subtitle: "Nothing planned. Recovery is where the fitness comes from.",
                           actionTitle: "Ride anyway", action: { app.rideAnyway() })
                .card()
        } else {
            ForEach(sessions) { session in
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    Button { app.openSession(session.id) } label: { SessionCard(session: session) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the session")
                    if session.status == .completed, let activity = training.activity(id: session.activityID) {
                        ActivityNumbers(activity: activity)
                    }
                    if session.status == .planned { startButton(session) }
                    if session.status == .planned, session.kind.isRide { suggestionRow(session) }
                    if let note = session.note {
                        Text(note).font(.footnote).foregroundStyle(Theme.textSecondary)
                    }
                }
                .card()
                .zoomSource(session.id, in: zoom)
            }
        }
    }

    @ViewBuilder private func startButton(_ session: PlannedSession) -> some View {
        if session.kind.isStrength {
            Button { app.startStrength(session) } label: {
                Label("Start strength", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        } else if session.kind.variant == .indoor {
            Button { app.rideSession(session) } label: {
                Label(AppTab.ridesInTheWorld ? "Ride in Zephyr Ride" : "Start ride", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        } else {
            HStack {
                Button { app.openSession(session.id) } label: {
                    Label("Ride outside", systemImage: "sun.max").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button { app.rideSession(session) } label: {
                    Label("Ride indoors", systemImage: "bicycle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
        }
    }

    /// Another workout like it, and what readiness suggests: a move on a low day, a longer ride on a great one.
    @ViewBuilder private func suggestionRow(_ session: PlannedSession) -> some View {
        if let move = training.readinessMove, move.sessionId == session.id {
            Banner(symbol: "gauge.with.dots.needle.0percent", message: move.message, tone: .caution,
                   actionTitle: move.day == nil ? "Make it easier" : "Move it", action: { app.perform(.replanTired) })
                .plannerAction(training.canPlan)
        }
        if let added = training.addedLoad, added.sessionId == session.id {
            Banner(symbol: "bolt.heart", message: added.message, tone: .positive, actionTitle: "Make it longer",
                   action: { Task { await app.acceptAddedLoad(added) } }, onDismiss: { app.declineAddedLoad() })
                .plannerAction(training.canPlan)
        }
        if training.actions(for: session)?.anotherLikeThis.allowed == true {
            Button { Task { await app.shuffle(session) } } label: {
                Label("Another workout like this", systemImage: "shuffle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .plannerAction(training.canPlan)
        }
    }

    @ViewBuilder private var recentSection: some View {
        let recent = Array(training.activities.suffix(3).reversed())
        if !recent.isEmpty {
            ActivityList(title: "Recent activities", activities: recent, onDelete: { activity in Task { await app.deleteActivity(activity) } },
                         footer: { NavigationLink("All activities") { AllActivitiesView() } })
        }
    }

    @ViewBuilder private var weatherSection: some View {
        let candidates = training.todaysSessions + training.upcoming
        let flagged = (training.todayAnswer?.weather ?? []).compactMap { swap in
            candidates.first { $0.id == swap.sessionId }.map { (swap, $0) }
        }
        if !flagged.isEmpty {
            SectionHeader(title: "Weather", detail: training.todayAnswer?.areaName)
            ForEach(flagged, id: \.0.sessionId) { swap, session in
                WeatherSwapCard(session: session, verdict: swap.verdict, options: swap.options) { option in
                    Task {
                        await training.swap(option, session: session, reason: swap.reason)
                        app.show("Swapped. Undo it from the session.")
                    }
                }
                .plannerAction(training.canPlan)
            }
        }
    }

    @ViewBuilder private var upcomingSection: some View {
        let upcoming = Array(training.upcoming.prefix(4))
        if !upcoming.isEmpty {
            SectionHeader(title: "Coming up")
            VStack(spacing: 0) {
                ForEach(upcoming) { session in
                    Button { app.openSession(session.id) } label: {
                        SessionCard(session: session, style: .compact, showsDay: true)
                            .padding(Theme.Spacing.md)
                    }
                    .buttonStyle(.plain)
                    .zoomSource(session.id, in: zoom)
                    if session.id != upcoming.last?.id { Divider().padding(.leading, 60) }
                }
            }
            .panel()
        }
    }

    private var tiredButton: some View {
        Button { app.perform(.replanTired) } label: {
            Label("Feeling tired? Ease the next days", systemImage: "battery.25percent")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .plannerAction(training.canPlan)
    }
}

struct SectionHeader: View {
    let title: String
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title.uppercased()).font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            Spacer()
            if let detail { Text(detail).font(.caption).foregroundStyle(Theme.textSecondary) }
        }
        .padding(.top, Theme.Spacing.sm)
        .accessibilityAddTraits(.isHeader)
    }
}

#Preview("Today") {
    TodayView().environment(AppSession.preview())
}
