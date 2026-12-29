// Views/PlanView.swift
// Zephyr
//
// The rolling plan: this week and the weeks ahead, day by day, with each week's phase and load.

import SwiftUI
import ZephyrKit

struct PlanView: View {
    @Environment(AppSession.self) private var app
    @Namespace private var zoom
    @State private var showsShaping = false

    private var weeks: [TrainingWeek] {
        let start = Calendar.training.startOfWeek(for: .now)
        return app.training.plan.weeks.filter { $0.start >= start }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    if let shaped = ShapeTrainingModel.summary(of: app.training.profile.trainingBias) {
                        Banner(symbol: "slider.horizontal.3", message: "Shaped: \(shaped).", tone: .positive,
                               actionTitle: "Change", action: { showsShaping = true })
                    }
                    if weeks.isEmpty {
                        EmptyStateView(systemImage: "calendar", title: "No plan yet",
                                       subtitle: "Finish onboarding and Zephyr builds your next weeks.")
                    }
                    ForEach(weeks) { week in
                        WeekSection(week: week, zoom: zoom)
                    }
                    Text("Zephyr plans three weeks ahead and re-plans every week from what you actually rode.")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(Theme.Spacing.lg)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .navigationTitle("Plan")
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .secondaryAction) {
                    NavigationLink { LibraryContent() } label: { Label("Library", systemImage: "books.vertical") }
                }
                #endif
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { app.perform(.sendWorkouts) } label: { Label("Send workouts", systemImage: "paperplane") }
                        Button { app.training.refreshPlan() } label: { Label("Re-plan from my rides", systemImage: "arrow.triangle.2.circlepath") }
                        Button { app.perform(.replanTired) } label: { Label("Ease the next days", systemImage: "battery.25percent") }
                        Button { showsShaping = true } label: { Label("Shape your training", systemImage: "slider.horizontal.3") }
                    } label: {
                        Label("Plan actions", systemImage: "ellipsis.circle")
                    }
                }
            }
            .sessionDestination(for: .plan, namespace: zoom)
            .sheet(isPresented: $showsShaping) {
                NavigationStack { ShapeTrainingView(isSheet: true) }
                    #if os(macOS)
                    .frame(minWidth: 560, minHeight: 680)
                    #endif
            }
        }
    }
}

private struct WeekSection: View {
    @Environment(AppSession.self) private var app
    let week: TrainingWeek
    let zoom: Namespace.ID

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            header
            VStack(spacing: 0) {
                ForEach(week.days, id: \.self) { day in
                    DayRow(day: day, sessions: week.sessions(on: day), zoom: zoom)
                    if day != week.days.last { Divider().padding(.leading, 64) }
                }
            }
            .panel()
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.cardTitle).foregroundStyle(Theme.textPrimary)
                Text("\(week.phase.title) · week \(week.weekInCycle) of 4")
                    .font(.subheadline)
                    .foregroundStyle(phaseColor)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Format.tss(week.plannedTSS)).font(.monoCaption)
                Text(Format.minutes(week.plannedMinutes)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var title: String {
        if week.contains(.now) { return "This week" }
        return "Week of \(Format.dayMonth(week.start))"
    }

    private var phaseColor: Color {
        switch week.phase {
        case .base: Theme.accent
        case .build: Theme.warning
        case .recovery: Theme.success
        }
    }
}

private struct DayRow: View {
    @Environment(AppSession.self) private var app
    let day: Date
    let sessions: [PlannedSession]
    let zoom: Namespace.ID

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            VStack(spacing: 0) {
                Text(day.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                    .font(.sectionLabel)
                Text(day.formatted(.dateTime.day()))
                    .font(.metricSmall)
            }
            .foregroundStyle(isToday ? Theme.accent : Theme.textSecondary)
            .frame(width: 40)
            .padding(.top, Theme.Spacing.xs)
            if sessions.isEmpty {
                Text("Rest")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.vertical, Theme.Spacing.sm)
                Spacer()
            } else {
                VStack(spacing: Theme.Spacing.sm) {
                    ForEach(sessions) { session in
                        Button { app.openSession(session.id) } label: {
                            SessionCard(session: session, style: .compact)
                        }
                        .buttonStyle(.plain)
                        .zoomSource(session.id, in: zoom)
                        .opacity(session.status == .skipped ? 0.5 : 1)
                    }
                }
            }
        }
        .padding(Theme.Spacing.md)
        .background(isToday ? Theme.selectionFill.opacity(0.5) : .clear)
    }

    private var isToday: Bool { Calendar.training.isDateInToday(day) }
}

#Preview("Plan") {
    PlanView().environment(AppSession.preview())
}
