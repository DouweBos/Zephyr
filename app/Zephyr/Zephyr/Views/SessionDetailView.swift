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
                            if let compliance = training.compliance(of: activity, for: session) {
                                SessionComplianceCard(compliance: compliance, verdict: SessionReview.verdict(activity, for: session))
                                if !compliance.timeInZone.isEmpty {
                                    TimeInZonesCard(seconds: compliance.timeInZone, period: "This workout")
                                }
                            }
                        }
                        if let template = session.rideTemplate, let variant = session.kind.variant {
                            SessionRideDetail(session: session, template: template, variant: variant)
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
        Banner(symbol: "arrow.triangle.swap", message: Self.swapMessage(swap),
               tone: .caution, actionTitle: "Undo", action: {
                   Haptics.play(.tap)
                   Task { await training.revertSwap(session: session) }
               })
        .plannerAction(training.canPlan)
    }

    /// A move the rider or Claude made reads as theirs ("Moved by you from Tuesday."), a weather move by its reason.
    static func swapMessage(_ swap: SessionSwap) -> String {
        let day = swap.originalDate.formatted(.dateTime.weekday(.wide))
        return switch swap.kind {
        case .custom: "Your own workout instead of \(SessionSwap.name(of: swap.originalKind))."
        case .move where swap.reason.hasPrefix("Moved"): "\(swap.reason) from \(day)."
        case .move: "Moved from \(day) because of \(swap.reason)."
        default: "\(swap.kind.title) because of \(swap.reason)."
        }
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
                .plannerAction(training.canPlan)
            }
        }
        if app.canSendToGarmin(session) {
            ToolbarItem(placement: .secondaryAction) {
                Button { Task { await app.sendToGarmin(session) } } label: {
                    Label("Send to Garmin", systemImage: "paperplane")
                }
            }
        }
        ToolbarItem(placement: .primaryAction) {
            AskClaudeButton(link: .session(id: session.id))
        }
        if session.kind.isRide, let name = session.rideTemplate?.name {
            let connections = app.connections
            let session = session
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: ZwoExport(name: name) { try await connections.zwoFile(for: session) },
                          preview: SharePreview("\(name).zwo")) {
                    Label("Share as .zwo", systemImage: "square.and.arrow.up")
                }
            }
        }
    }
}

struct StrengthPlanList: View {
    let template: StrengthSessionTemplate
    let equipment: Equipment

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("EXERCISES · \(equipment.title.uppercased())")
                .font(.sectionLabel)
                .foregroundStyle(Theme.textSecondary)
                .padding([.horizontal, .top], Theme.Spacing.md)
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
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(prescription.sets)×\(prescription.reps)\(prescription.isTimed ? "s" : "")")
                                .font(.metricSmall)
                            Text("\(prescription.restSec) s rest").font(.monoCaption).foregroundStyle(Theme.textSecondary)
                        }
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

#Preview("Session detail") {
    let app = AppSession.preview()
    let id = app.training.currentWeek?.sessions.first { $0.kind.isRide && $0.status == .planned }?.id ?? ""
    NavigationStack { SessionDetailView(sessionID: id) }.environment(app)
}

#Preview("Session detail, maximal sustainable effort") {
    let app = AppSession.preview()
    let session = app.training.plan.weeks.flatMap(\.sessions).first {
        $0.status == .planned && $0.rideTemplate?.offersMaxSustainableEffort == true
    }
    if let template = session?.rideTemplate {
        var profile = app.training.profile
        profile.setMaxSustainableEffort(true, for: template.family)
        app.training.editProfile(profile)
    }
    return NavigationStack { SessionDetailView(sessionID: session?.id ?? "") }.environment(app)
}

#Preview("Session detail, strength") {
    let app = AppSession.preview()
    let id = app.training.plan.weeks.flatMap(\.sessions).first { $0.kind.isStrength }?.id ?? ""
    NavigationStack { SessionDetailView(sessionID: id) }.environment(app)
}
