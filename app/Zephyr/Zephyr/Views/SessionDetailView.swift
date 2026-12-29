// Views/SessionDetailView.swift
// Zephyr
//
// One session in full: its shape and steps in watts, indoor or outdoor, the weather, and how to start it.

import SwiftUI
import ZephyrKit

struct SessionDetailView: View {
    @Environment(AppSession.self) private var app
    let sessionID: String
    @State private var swapping: PlannedSession?

    private var training: TrainingStore { app.training }

    var body: some View {
        Group {
            if let session = training.session(id: sessionID) {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                        header(session)
                        if let swap = session.swap { swapBanner(session, swap) }
                        if let activity = training.activity(id: session.activityID) {
                            CompletedActivityCard(activity: activity)
                            if let compliance = activity.compliance {
                                SessionComplianceCard(compliance: compliance, verdict: Replanner.verdict(activity, for: session))
                                if !compliance.timeInZone.isEmpty {
                                    TimeInZonesCard(seconds: compliance.timeInZone, period: "This workout")
                                }
                            }
                        }
                        if let template = session.rideTemplate, let variant = session.kind.variant {
                            RideDetail(session: session, template: template, variant: variant)
                        } else if let template = session.strengthTemplate {
                            StrengthPlanList(template: template, equipment: training.profile.equipment)
                        }
                    }
                    .padding(Theme.Spacing.lg)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                }
                .safeAreaInset(edge: .bottom) {
                    if session.status == .planned { actionBar(session) }
                }
                .navigationTitle(session.title)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar { toolbar(session) }
                .sheet(item: $swapping) { CustomSwapSheet(session: $0).sheetFrame(width: 560, height: 640) }
            } else {
                EmptyStateView(systemImage: "calendar.badge.exclamationmark", title: "Session not found",
                               subtitle: "The plan changed since this was opened.")
            }
        }
        .background(Theme.background)
    }

    private func header(_ session: PlannedSession) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("\(Format.relativeDay(session.date)) · \(session.categoryTitle)".uppercased())
                .font(.sectionLabel)
                .foregroundStyle(Theme.textSecondary)
            Text(session.title).font(.pageTitle).foregroundStyle(Theme.textPrimary)
            Text(session.rideTemplate?.summary ?? session.strengthTemplate?.summary ?? "")
                .font(.body)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Theme.Spacing.xl) {
                MetricTile(label: "Duration", value: Format.minutes(session.durationMinutes))
                MetricTile(label: "Load", value: Format.tss(session.plannedTSS))
                if let template = session.rideTemplate, let variant = session.kind.variant {
                    MetricTile(label: "IF", value: String(format: "%.2f", template.intensityFactor(for: variant)))
                }
            }
            .padding(.top, Theme.Spacing.xs)
        }
    }

    private func swapBanner(_ session: PlannedSession, _ swap: SessionSwap) -> some View {
        Banner(symbol: "arrow.triangle.swap", message: swap.kind == .custom
                   ? "Your own workout instead of \(SessionSwap.name(of: swap.originalKind))."
                   : "\(swap.kind.title) because of \(swap.reason).",
               tone: .caution, actionTitle: "Undo", action: {
                   training.revertSwap(session: session)
                   Haptics.play(.tap)
               })
    }

    private func actionBar(_ session: PlannedSession) -> some View {
        Group {
            if session.kind.isStrength {
                Button { app.startStrength(session) } label: {
                    Label("Start strength", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
            } else {
                HStack {
                    Button { app.rideSession(session) } label: {
                        Label(rideTitle(session), systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    // The world is the default where it renders; the plain ERG ride stays one click away.
                    if AppTab.ridesInTheWorld {
                        Button { app.startRide(session) } label: {
                            Label("Ride without the world", systemImage: "bolt").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .padding(Theme.Spacing.lg)
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private func rideTitle(_ session: PlannedSession) -> String {
        if AppTab.ridesInTheWorld { return "Ride in Zephyr Ride" }
        return session.kind.variant == .indoor ? "Start ride" : "Ride indoors now"
    }

    @ToolbarContentBuilder
    private func toolbar(_ session: PlannedSession) -> some ToolbarContent {
        if session.status == .planned, app.isSignedIn {
            ToolbarItem(placement: .secondaryAction) {
                Button { swapping = session } label: {
                    Label("Swap for a custom workout", systemImage: "rectangle.2.swap")
                }
            }
        }
        ToolbarItem(placement: .primaryAction) {
            AskClaudeButton(link: .session(id: session.id))
        }
        if session.kind.isRide, let file = app.connections.zwoFile(for: session) {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: file) { Label("Share as .zwo", systemImage: "square.and.arrow.up") }
            }
        }
    }
}

private struct RideDetail: View {
    @Environment(AppSession.self) private var app
    let session: PlannedSession
    let template: WorkoutTemplate
    let variant: RideVariant

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            if session.status == .planned {
                Picker("Where", selection: Binding(
                    get: { variant },
                    set: { app.training.setVariant($0, for: session) }
                )) {
                    ForEach(RideVariant.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("Indoor or outdoor")
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                WorkoutProfileView(steps: template.steps(for: variant), height: 96)
                StepList(steps: template.steps(for: variant), ftp: app.training.ftp)
            }
            .card()
            if variant == .outdoor {
                outdoor
            }
        }
    }

    private var outdoor: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Label("Where to ride it", systemImage: "map").font(.cardTitle)
            Text(template.category.outdoorCue).font(.subheadline).foregroundStyle(Theme.textSecondary)
            if let verdict = app.weather.verdict(for: session, thresholds: app.training.profile.weather), let hour = verdict.headline {
                Divider()
                HStack {
                    Image(systemName: hour.symbol).foregroundStyle(verdict.passes ? Theme.success : Theme.warning)
                    Text(verdict.passes
                         ? "\(hour.condition), \(Int(hour.temperatureC.rounded()))°"
                         : verdict.issues.map(\.title).joined(separator: " · "))
                        .font(.subheadline)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .card()
    }
}

private struct StepList: View {
    let steps: [WorkoutStep]
    let ftp: Double

    var body: some View {
        VStack(spacing: 6) {
            ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                HStack {
                    RoundedRectangle(cornerRadius: 2).fill(Theme.zone(step.target)).frame(width: 4, height: 18)
                    Text(label(step)).font(.subheadline).foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text(Format.clock(step.durationSec)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
                    Text(watts(step)).font(.monoCaption).frame(minWidth: 84, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func label(_ step: WorkoutStep) -> String {
        let base = switch step.kind {
        case .warmup: "Warm-up"
        case .cooldown: "Cool-down"
        case .recovery: "Recover"
        case .interval: "Interval"
        case .steady: "Steady"
        }
        return step.cadence.map { "\(base) · \($0) rpm" } ?? base
    }

    private func watts(_ step: WorkoutStep) -> String {
        let low = Int((step.powerLow * ftp).rounded()), high = Int((step.powerHigh * ftp).rounded())
        return low == high ? "\(low) W" : "\(low)–\(high) W"
    }
}

struct StrengthPlanList: View {
    let template: StrengthSessionTemplate
    let equipment: Equipment

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(template.exercises) { prescription in
                if let exercise = StrengthLibrary.exercise(id: prescription.exerciseID) {
                    let variant = exercise.variant(for: equipment)
                    HStack(alignment: .top, spacing: Theme.Spacing.md) {
                        Image(systemName: exercise.pattern.symbol)
                            .frame(width: 28)
                            .foregroundStyle(Theme.info)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(variant.name).font(.rowTitle)
                            Text(variant.cue).font(.caption).foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        Text("\(prescription.sets)×\(prescription.reps)\(prescription.isTimed ? "s" : "")")
                            .font(.metricSmall)
                    }
                    .padding(Theme.Spacing.md)
                    .accessibilityElement(children: .combine)
                    if prescription.id != template.exercises.last?.id { Divider().padding(.leading, 56) }
                }
            }
        }
        .panel()
    }
}

struct CompletedActivityCard: View {
    let activity: Activity

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Label("Done: \(activity.name)", systemImage: "checkmark.circle.fill")
                .font(.cardTitle)
                .foregroundStyle(Theme.success)
            HStack(spacing: Theme.Spacing.xl) {
                MetricTile(label: "Time", value: Format.minutes(activity.durationSec / 60))
                MetricTile(label: "Load", value: Format.tss(activity.tss ?? 0))
                if let np = activity.normalizedPower { MetricTile(label: "NP", value: Format.watts(np)) }
                if let hr = activity.avgHeartRate { MetricTile(label: "HR", value: "\(Int(hr))") }
            }
        }
        .card()
    }
}

#Preview("Session detail") {
    let app = AppSession.preview()
    let id = app.training.currentWeek?.sessions.first { $0.kind.isRide && $0.status == .planned }?.id ?? ""
    NavigationStack { SessionDetailView(sessionID: id) }.environment(app)
}

#Preview("Session detail, strength") {
    let app = AppSession.preview()
    let id = app.training.plan.weeks.flatMap(\.sessions).first { $0.kind.isStrength }?.id ?? ""
    NavigationStack { SessionDetailView(sessionID: id) }.environment(app)
}
