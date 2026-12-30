// Ride/Events/EventDetailView.swift
// Zephyr
//
// One event before joining: the route and its laps, the field, what it'll cost, how it sits with today's plan (and what
// the replan will do), and Join once its pen is open.

import SwiftUI
import ZephyrKit

struct EventDetailView: View {
    @Environment(AppSession.self) private var app
    let event: RideEvent
    @State private var now = Date.now

    var body: some View {
        let fit = app.eventFit(event)
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                header
                if let route = EngineRoutes.route(id: event.routeID) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        Text("\(route.name), \(event.course)")
                            .font(.headline).foregroundStyle(Theme.textPrimary)
                        ElevationProfileView(route: route, height: 90)
                        SurfaceStripView(route: route, height: 4)
                    }
                    .card()
                }
                if let template = event.workoutID.flatMap(WorkoutLibrary.template(id:)) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        Text("Everyone rides \(template.name) in ERG").font(.headline).foregroundStyle(Theme.textPrimary)
                        WorkoutProfileView(steps: template.steps(for: .indoor))
                    }
                    .card()
                }
                planCard(fit)
                join(fit)
            }
            .padding(Theme.Spacing.lg)
            .frame(maxWidth: 760, alignment: .leading)
        }
        .background(Theme.background)
        .navigationTitle(event.name)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                now = .now
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Label(event.kind.title, systemImage: event.kind.symbol).font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            Text("\(event.name) at \(event.start.formatted(date: .omitted, time: .shortened))").font(.pageTitle)
                .foregroundStyle(Theme.textPrimary)
            Text(lineUp).font(.subheadline).foregroundStyle(Theme.textSecondary)
        }
    }

    private var lineUp: String {
        let category = app.eventDay.category?.rawValue ?? ""
        switch event.kind {
        case .race:
            let finish = event.isSummitFinish ? "a summit finish at the top of the climb" : "a finish"
            return "\(event.fieldSize) riders, most in your category (\(category)), a neutral roll-out, sprint and KOM points, \(finish)."
        case .groupRide:
            let leader = String(format: "%.1f", event.leaderWattsPerKg ?? 2)
            return "\(event.fieldSize) riders behind a leader at \(leader) W/kg, who waits for anyone dropped."
        case .groupWorkout:
            return "\(event.fieldSize) riders on the same workout: ERG sets everyone's resistance, so the group stays together."
        }
    }

    private func planCard(_ fit: EventFit) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            if let load = fit.load {
                HStack(spacing: Theme.Spacing.xl) {
                    MetricTile(label: "Time", value: Format.minutes(load.minutes))
                    MetricTile(label: "Load", value: Format.tss(load.tss))
                    MetricTile(label: "Intensity", value: String(format: "%.2f", load.intensityFactor))
                }
            }
            switch fit.verdict {
            case .ridesSession(let session):
                Label("This is \(SessionReview.name(of: session)), today's session: it counts in your plan.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Theme.success)
            case .standsIn(let session):
                Label("Close enough to \(SessionReview.name(of: session)) in load and intensity to stand in for it.",
                      systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Theme.success)
            case .offPlan:
                ForEach(fit.warnings, id: \.self) { warning in
                    Label(warning.message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning)
                }
                if fit.warnings.isEmpty {
                    Label("Counts as an extra ride: the plan adjusts after it.", systemImage: "info.circle").foregroundStyle(Theme.textSecondary)
                }
            }
        }
        .font(.subheadline)
        .card()
    }

    @ViewBuilder private func join(_ fit: EventFit) -> some View {
        let warns = fit.verdict == .offPlan && !fit.warnings.isEmpty
        if event.canJoin(at: now) {
            Button { Task { await app.joinEventWhenReady(event) } } label: {
                Label(warns ? "Join anyway" : "Join", systemImage: "play.fill").frame(maxWidth: 240)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityLabel("Join \(event.name)")
        } else {
            HStack(spacing: Theme.Spacing.md) {
                if app.eventDay.isSignedUp(event) {
                    Label("Signed up", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                } else if app.isSignedIn, event.start > now {
                    Button { Task { await app.training.signUp(for: event) } } label: { Label("Sign up", systemImage: "person.badge.plus") }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Sign up for \(event.name)")
                }
                Text(EventRow.status(event, now: now) + ". The pen opens 10 minutes before the start.")
                    .foregroundStyle(Theme.textSecondary)
            }
            .font(.subheadline)
        }
    }
}

#Preview("Event detail") {
    let app = AppSession.preview()
    return NavigationStack { EventDetailView(event: app.eventsToday.first { $0.kind == .race }!) }
        .environment(app)
        .frame(width: 900, height: 800)
}
