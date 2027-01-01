// Ride/RideSummaryCard.swift
// Zephyr
//
// After a Zephyr Ride: a still from it, what it was, the XP, level and badges the server gave it, the segments and the
// time in pacer groups, the route and trace, its gallery, how the workout went, what the plan made of it, and the upload.

import SwiftUI
import ZephyrKit

/// After the ride: what it was, saved or too short to keep.
struct RideSummaryCard: View {
    let ride: ZephyrRideSession
    /// What the plan changed because of this ride.
    var planChanges: [String] = []
    /// Power bests this ride set.
    var records: [PowerRecord] = []
    /// The XP, level-up and badges this ride earned.
    var progress: ProgressMoment?
    /// Where the upload stands; the server's answer brings `progress` and `judged`.
    var upload = RideUploadState.saved
    /// The server's judgement of the ride, shown in place of the ride's provisional one once it's in.
    var judged: Activity?
    /// The save step while the ride waits for it; nil once saved.
    var save: RideSaveModel?
    /// The server's week, streak, form and bests for the ride.
    var report = RideReportState.unavailable
    var onSave: () -> Void = {}
    var onDiscard: () -> Void = {}
    let done: () -> Void
    @State private var developing = true

    private var activity: Activity? { judged ?? ride.savedActivity }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                RideSummaryHero(still: ride.heroStill, routeID: ride.route.id, title: heroTitle,
                                subtitle: subtitle, developing: developing && activity != nil)
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    if let activity { details(activity) } else {
                        Text("Rides shorter than a minute aren't kept.").foregroundStyle(Theme.textSecondary)
                    }
                    footer
                }
                .padding(Theme.Spacing.xl)
            }
            // A card in the middle of the road, not a band across a wide window.
            .frame(maxWidth: 880, alignment: .leading)
            // Mostly opaque: clear glass let the riders on the road show through the numbers.
            .background(Theme.surface.opacity(0.86), in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
            .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.glass))
            .padding(Theme.Spacing.xl)
            .frame(maxWidth: .infinity)
        }
        // The world dims behind the summary, as a game's results screen does, so the numbers read over a busy road.
        .background(Theme.World.vignette.opacity(0.55).ignoresSafeArea())
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center)
        .task {
            ride.snapFinish()
            // The finish still takes a frame or two; past this the stand-in stays without a spinner.
            try? await Task.sleep(for: .seconds(4))
            developing = false
        }
    }

    private var heroTitle: String {
        guard activity != nil else { return "Ride not saved" }
        return save == nil ? "Ride saved" : "Ride finished"
    }

    private var subtitle: String {
        let day = (activity?.startDate ?? .now).formatted(.dateTime.weekday(.wide).day().month(.wide))
        return "\(ride.title) · \(day)"
    }

    @ViewBuilder private func details(_ activity: Activity) -> some View {
        HStack(spacing: Theme.Spacing.xl) {
            MetricTile(label: "Time", value: Format.clock(activity.durationSec))
            MetricTile(label: "Distance", value: Format.km(activity.distanceM ?? 0))
            MetricTile(label: "Climbed", value: "\(Int(activity.elevationM ?? 0)) m")
            MetricTile(label: "Load", value: Format.tss(activity.tss ?? 0))
            MetricTile(label: "NP", value: Format.watts(activity.normalizedPower))
        }
        RideProgressReveal(moment: progress, upload: upload)
        RideWeekFormCard(state: report)
        if let result = activity.eventResult { EventResultCard(result: result) }
        segmentsAndGroups(activity)
        routeAndTrace(activity)
        if activity.hasPower {
            RidePowerCard(rideBests: activity.meanMax ?? [:], report: report.report, histogram: ride.powerHistogram, ftp: ride.ftp)
        }
        if save == nil, !ride.gallery.stills.isEmpty { RideGalleryStrip(stills: ride.gallery.stills) }
        // A test is judged by what it measured, not by intervals hit, as indoors.
        if ride.workoutPart?.template.test == nil, let compliance = activity.compliance ?? ride.compliance {
            ComplianceSummaryView(compliance: compliance)
        }
        if !ride.testResults.isEmpty {
            TestResultsCard(results: ride.testResults, ftp: ride.ftp, suggestedFTP: ride.suggestedFTP,
                            accepted: ride.acceptedFTP) { ride.acceptSuggestedFTP() }
        }
        if !records.isEmpty { RideRecordsRow(records: records) }
        if let session = ride.plannedSession {
            let cutShort = Self.isCutShort(activity, for: session)
            Label(Self.planLine(session.title, cutShort: cutShort),
                  systemImage: cutShort ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .font(.subheadline)
                .foregroundStyle(cutShort ? Theme.warning : Theme.success)
        }
        ForEach(planChanges, id: \.self) { change in
            Label(change, systemImage: "arrow.triangle.2.circlepath").font(.subheadline).foregroundStyle(Theme.textPrimary)
        }
    }

    /// The segment results beside the time in pacer groups, one above the other when the card is narrow.
    @ViewBuilder private func segmentsAndGroups(_ activity: Activity) -> some View {
        let efforts = activity.segmentEfforts ?? []
        if !efforts.isEmpty || !ride.groupTimes.isEmpty {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Theme.Spacing.md) { segmentsAndGroupsTiles(efforts) }
                VStack(alignment: .leading, spacing: Theme.Spacing.md) { segmentsAndGroupsTiles(efforts) }
            }
        }
    }

    @ViewBuilder private func segmentsAndGroupsTiles(_ efforts: [SegmentEffort]) -> some View {
        if !efforts.isEmpty {
            SegmentEffortsCard(efforts: efforts, history: ride.history)
                .padding(Theme.Spacing.md)
                .frame(minWidth: 360, maxWidth: .infinity, alignment: .topLeading)
                .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        }
        if !ride.groupTimes.isEmpty {
            RideGroupTimes(times: ride.groupTimes)
                .padding(Theme.Spacing.md)
                .frame(minWidth: 240, maxWidth: .infinity, alignment: .topLeading)
                .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        }
    }

    @ViewBuilder private var footer: some View {
        if let save, ride.savedActivity != nil {
            RideSaveCard(save: save, stills: ride.gallery.stills, onSave: onSave, onDiscard: onDiscard)
        } else {
            doneFooter
        }
    }

    private var doneFooter: some View {
        HStack(spacing: Theme.Spacing.md) {
            Button("Done", action: done).buttonStyle(.borderedProminent).controlSize(.large)
            if let activity = ride.savedActivity {
                if let data = ride.savedFIT {
                    let file = FITFile(activity: activity, data: data)
                    ShareLink(item: file, preview: SharePreview(file.fileName)) {
                        Label("Export FIT", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .accessibilityHint("Shares the ride as a .fit file for Strava, Garmin Connect or TrainingPeaks")
                }
                #if os(macOS)
                // The Mac's docked panel only: on the iPhone the summary is itself a sheet.
                AskClaudeButton(link: .activity(id: activity.id), question: "How did this ride go?", before: done)
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                #endif
                Spacer(minLength: Theme.Spacing.md)
                RideUploadStatus(state: upload)
            }
        }
    }
}

extension RideSummaryCard {
    /// Where it went and how: the route on the island's map beside power, heart rate and elevation over the ride.
    func routeAndTrace(_ activity: Activity) -> some View {
        // Side by side where the chart keeps room for its legend; stacked at a phone's width.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: Theme.Spacing.lg) { map; trace(activity, minWidth: 300) }
            VStack(alignment: .leading, spacing: Theme.Spacing.md) { map; trace(activity, minWidth: nil) }
        }
    }

    private var map: some View {
        RideMinimap(route: ride.route, distance: ride.distance, zoom: .route)
            .frame(width: 170, height: 170)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
            .accessibilityLabel("Map of the ride")
    }

    @ViewBuilder private func trace(_ activity: Activity, minWidth: CGFloat?) -> some View {
        if let streams = activity.streams {
            RideTraceChart(streams: streams, height: 140)
                .frame(minWidth: minWidth, maxWidth: .infinity)
        }
    }

    /// Cut short, the session isn't "done": the plan rides it again, so the summary mustn't say both.
    static func isCutShort(_ activity: Activity, for session: PlannedSession) -> Bool {
        SessionReview.verdict(activity, for: session) == .cutShort
    }

    static func planLine(_ title: String, cutShort: Bool) -> String {
        cutShort ? "\(title) was cut short; the ride still counts toward your fitness."
            : "\(title) is done in your plan; the ride counts toward your fitness."
    }
}

#Preview("Ride summary, not saved") {
    let app = AppSession.preview()
    app.startZephyrRide(route: AppSession.freeRideStart.route)
    return RideSummaryCard(ride: app.zephyrRide!) {}
        .environment(app)
        .padding()
        .background(Theme.World.sky)
}

extension RideSummaryCard {
    /// Five minutes on Polder Loop at 200 W, finished, for previews.
    static func previewRide(_ app: AppSession) -> ZephyrRideSession? {
        guard let route = EngineRoutes.route(id: "polder-loop") else { return nil }
        app.startZephyrRide(route: route)
        guard let ride = app.zephyrRide else { return nil }
        ride.worldLoading(.ready)
        (app.trainer as? MockTrainer)?.simulate(power: 200)
        ride.start()
        for _ in 1...3_000 { ride.tick(dt: 0.1) }
        ride.finish()
        return ride
    }
}

#Preview("Ride summary, scoring") {
    let app = AppSession.preview()
    return RideSummaryCard(ride: RideSummaryCard.previewRide(app)!, upload: .sending) {}
        .environment(app)
        .frame(width: 1_000, height: 900)
        .background(Theme.World.sky)
}

#Preview("Ride summary, scored") {
    let app = AppSession.preview()
    return RideSummaryCard(ride: RideSummaryCard.previewRide(app)!, progress: .preview, upload: .saved) {}
        .environment(app)
        .frame(width: 1_000, height: 900)
        .background(Theme.World.sky)
}

#Preview("Ride summary, waiting to save") {
    let app = AppSession.preview()
    let ride = RideSummaryCard.previewRide(app)!
    let save = RideSaveModel(activity: ride.savedActivity!, fit: nil, defaultTitle: "Polder Loop in Aeolia")
    return RideSummaryCard(ride: ride, upload: .unsaved, save: save, report: .ready(.preview)) {}
        .environment(app)
        .frame(width: 1_000, height: 900)
        .background(Theme.World.sky)
}
