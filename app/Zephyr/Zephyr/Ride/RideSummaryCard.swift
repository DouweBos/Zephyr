// Ride/RideSummaryCard.swift
// Zephyr
//
// After a Zephyr Ride: what it was, how the workout went, the segments, and what the plan made of it.

import SwiftUI
import ZephyrKit

/// After the ride: what it was, saved or too short to keep.
struct RideSummaryCard: View {
    let ride: ZephyrRideSession
    /// What the plan changed because of this ride.
    var planChanges: [String] = []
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
                if let compliance = ride.compliance { ComplianceSummaryView(compliance: compliance) }
                if let efforts = activity.segmentEfforts { SegmentEffortsCard(efforts: efforts, history: ride.history) }
                if let session = ride.plannedSession {
                    Label("\(session.title) is done in your plan; the ride counts toward your fitness.", systemImage: "checkmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Theme.success)
                }
                ForEach(planChanges, id: \.self) { change in
                    Label(change, systemImage: "arrow.triangle.2.circlepath").font(.subheadline).foregroundStyle(Theme.textPrimary)
                }
            } else {
                Text("Rides shorter than a minute aren't kept.").foregroundStyle(Theme.textSecondary)
            }
            HStack(spacing: Theme.Spacing.md) {
                Button("Done", action: done).buttonStyle(.borderedProminent).controlSize(.large)
                if let activity = ride.savedActivity {
                    let file = FITFile(activity: activity)
                    ShareLink(item: file, preview: SharePreview(file.fileName)) {
                        Label("Export FIT", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .accessibilityHint("Shares the ride as a .fit file for Strava, Garmin Connect or TrainingPeaks")
                }
            }
        }
        .padding(Theme.Spacing.xl)
        .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
    }
}

#Preview("Ride summary, not saved") {
    let app = AppSession.preview()
    app.startZephyrRide(route: AppSession.freeRideStart.route)
    return RideSummaryCard(ride: app.zephyrRide!) {}
        .padding()
        .background(Theme.World.sky)
}
