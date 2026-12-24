// Views/SamplePlansView.swift
// Zephyr
//
// One cycle per focus for a template rider, so the plans can be judged before signing in.

import SwiftUI
import ZephyrKit

struct SamplePlansView: View {
    var body: some View {
        NavigationStack { SamplePlansContent() }
    }
}

struct SamplePlansContent: View {
    @Environment(AppSession.self) private var app

    var body: some View {
        CatalogGate {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    Text(app.isSignedIn ? "What a cycle looks like for each focus, for a rider starting fresh."
                         : "What a cycle looks like for each focus. Sign in to fit one to your fitness and week.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                    ForEach(TrainingFocus.allCases) { focus in
                        NavigationLink { SamplePlanDetail(focus: focus) } label: { FocusCard(focus: focus) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(Theme.Spacing.lg)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Theme.background)
        .navigationTitle("Sample Plans")
    }
}

private struct FocusCard: View {
    let focus: TrainingFocus

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: focus.symbol)
                .font(.title2)
                .foregroundStyle(Theme.accent)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(focus.title).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                Text(focus.summary).font(.caption).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(Theme.textSecondary).accessibilityHidden(true)
        }
        .card(padding: Theme.Spacing.md)
        .accessibilityElement(children: .combine)
    }
}

struct SamplePlanDetail: View {
    @Environment(AppSession.self) private var app
    let focus: TrainingFocus
    @State private var hours = 8.0

    static let hourOptions: [Double] = [5, 8, 12]

    /// A rider with a plan changes theirs; onboarding opens on this focus and these hours with the rest kept.
    private var switches: Bool { app.isSignedIn && app.training.onboarded }

    private var plan: TrainingPlan {
        PlanGenerator.sample(focus: focus, weeklyHours: hours, start: .now)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                Text(focus.summary).font(.subheadline).foregroundStyle(Theme.textSecondary)
                Picker("Hours a week", selection: $hours) {
                    ForEach(Self.hourOptions, id: \.self) { Text("\(Int($0)) h a week").tag($0) }
                }
                .pickerStyle(.segmented)
                ForEach(plan.weeks) { week in SampleWeekCard(week: week) }
            }
            .padding(Theme.Spacing.lg)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle(focus.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(switches ? "Switch to this plan" : "Start this plan") { app.startSamplePlan(focus: focus, hours: hours) }
                    .accessibilityLabel("\(switches ? "Switch to" : "Start") the \(focus.title) plan at \(Int(hours)) hours a week")
            }
        }
    }
}

private struct SampleWeekCard: View {
    let week: TrainingWeek

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Text("\(week.phase.title) week \(week.weekInCycle) of \(Periodization.cycleLength)")
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(Format.tss(week.targetTSS)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
            Text(week.phase.summary).font(.caption).foregroundStyle(Theme.textSecondary)
            ForEach(week.sessions) { session in
                if let template = session.rideTemplate {
                    NavigationLink { WorkoutTemplateDetail(template: template) } label: { SampleSessionRow(session: session) }
                        .buttonStyle(.plain)
                } else {
                    SampleSessionRow(session: session)
                }
            }
        }
        .card(padding: Theme.Spacing.md)
    }
}

private struct SampleSessionRow: View {
    let session: PlannedSession

    private var color: Color {
        session.rideTemplate.map { Theme.category($0.category) } ?? Theme.textSecondary
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Text(session.date.formatted(.dateTime.weekday(.abbreviated)))
                .font(.monoCaption)
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 36, alignment: .leading)
            Image(systemName: session.symbol).foregroundStyle(color).frame(width: 22).accessibilityHidden(true)
            Text(session.title).font(.subheadline).foregroundStyle(Theme.textPrimary).lineLimit(2)
            Spacer()
            Text("\(Format.minutes(session.durationMinutes)) · \(Format.tss(session.plannedTSS))")
                .font(.monoCaption)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

#Preview("Sample plans") {
    SamplePlansView().environment(AppSession.mock(signedIn: false))
}

#Preview("Sample plan, signed in") {
    NavigationStack { SamplePlanDetail(focus: .sprint) }
        .environment(AppSession.preview())
}

#Preview("Sample plan") {
    NavigationStack { SamplePlanDetail(focus: .climbing) }
        .environment(AppSession.mock(signedIn: false))
}
