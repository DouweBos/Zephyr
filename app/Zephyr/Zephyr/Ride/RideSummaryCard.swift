// Ride/RideSummaryCard.swift
// Zephyr
//
// After a Zephyr Ride: what it was, its gallery, how the workout went, the segments, what the plan made of it, and the XP,
// level and badges it earned.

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
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            Text(ride.savedActivity == nil ? "Ride not saved" : "Ride saved").font(.title2.bold()).foregroundStyle(Theme.textPrimary)
            if let activity = ride.savedActivity {
                HStack(spacing: Theme.Spacing.xl) {
                    MetricTile(label: "Time", value: Format.clock(activity.durationSec))
                    MetricTile(label: "Distance", value: Format.km(activity.distanceM ?? 0))
                    MetricTile(label: "Climbed", value: "\(Int(activity.elevationM ?? 0)) m")
                    MetricTile(label: "Load", value: Format.tss(activity.tss ?? 0))
                    MetricTile(label: "NP", value: Format.watts(activity.normalizedPower))
                }
                if let result = activity.eventResult { EventResultCard(result: result) }
                if !ride.groupTimes.isEmpty { RideGroupTimes(times: ride.groupTimes) }
                routeAndTrace(activity)
                if !ride.gallery.stills.isEmpty { RideGalleryStrip(stills: ride.gallery.stills) }
                // A test is judged by what it measured, not by intervals hit, as indoors.
                if ride.workoutPart?.template.test == nil, let compliance = ride.compliance {
                    ComplianceSummaryView(compliance: compliance)
                }
                if !ride.testResults.isEmpty {
                    TestResultsCard(results: ride.testResults, ftp: ride.ftp, suggestedFTP: ride.suggestedFTP,
                                    accepted: ride.acceptedFTP) { ride.acceptSuggestedFTP() }
                }
                if !records.isEmpty { RideRecordsRow(records: records) }
                if let efforts = activity.segmentEfforts { SegmentEffortsCard(efforts: efforts, history: ride.history) }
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
                if let progress { ProgressMomentView(moment: progress) }
            } else {
                Text("Rides shorter than a minute aren't kept.").foregroundStyle(Theme.textSecondary)
            }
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
                }
            }
        }
        .padding(Theme.Spacing.xl)
        // A card in the middle of the road, not a band across a wide window.
        .frame(maxWidth: 720, alignment: .leading)
        .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
    }
}

extension RideSummaryCard {
    /// Where it went and how: the route on the island's map beside power, heart rate and elevation over the ride.
    @ViewBuilder func routeAndTrace(_ activity: Activity) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.lg) {
            RideMinimap(route: ride.route, distance: ride.distance, zoom: .route)
                .frame(width: 170, height: 170)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
                .accessibilityLabel("Map of the ride")
            if let streams = activity.streams {
                RideTraceChart(streams: streams, height: 140)
                    .frame(maxWidth: .infinity)
            }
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

/// The power bests a ride set, one trophy each, beside how much they moved.
struct RideRecordsRow: View {
    let records: [PowerRecord]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("New bests").font(.cardTitle).foregroundStyle(Theme.textPrimary)
            HStack(spacing: Theme.Spacing.lg) {
                ForEach(records) { record in
                    VStack(alignment: .leading, spacing: 2) {
                        Label(PowerCurve.label(for: record.seconds), systemImage: "trophy.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.warning)
                        Text(Format.watts(record.watts)).font(.metricSmall).foregroundStyle(Theme.textPrimary)
                        Text("+\(Int((record.watts - record.previous).rounded())) W").font(.monoCaption).foregroundStyle(Theme.success)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("New \(PowerCurve.label(for: record.seconds)) best")
                    .accessibilityValue("\(Int(record.watts.rounded())) watts, \(Int((record.watts - record.previous).rounded())) more")
                }
            }
        }
    }
}

#Preview("Ride new bests") {
    RideRecordsRow(records: [PowerRecord(seconds: 5, watts: 912, previous: 880), PowerRecord(seconds: 60, watts: 486, previous: 471),
                             PowerRecord(seconds: 300, watts: 334, previous: 329)])
        .padding()
        .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
        .padding()
        .background(Theme.World.sky)
}

/// How long the ride spent in each pacer's group, a minute or more: "Rode with Ansel Hart's group for 23 min".
struct RideGroupTimes: View {
    let times: [PacerGroupTime]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            ForEach(times, id: \.pacer) { time in
                Label(time.line, systemImage: "person.3.fill")
                    .font(.callout)
                    .foregroundStyle(Theme.textPrimary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Ride summary, with a pacer's group") {
    RideGroupTimes(times: [PacerGroupTime(pacer: "Ansel Hart", seconds: 1_380), PacerGroupTime(pacer: "Marit Dahl", seconds: 240)])
        .padding()
        .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
        .padding()
        .background(Theme.World.sky)
}
