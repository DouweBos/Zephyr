// Views/ActivityDetailView.swift
// Zephyr
//
// One activity in full: its numbers, the session it completed, its streams as charts, laps, time in zones, the route
// on a map, its stills from Zephyr Ride, and a link to it on Strava.

import SwiftUI
import ZephyrKit

struct ActivityDetailView: View {
    @Environment(AppSession.self) private var app
    let activityID: String
    @State private var stills: [RideStill] = []

    private var training: TrainingStore { app.training }

    var body: some View {
        Group {
            if let activity = training.activity(id: activityID) {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                        header(activity)
                        if let log = activity.strength { StrengthSetsCard(log: log, equipment: training.profile.equipment) }
                        if activity.strength != nil || activity.sport.isRide { effort(activity) }
                        if !stills.isEmpty { RideGalleryStrip(stills: stills).card() }
                        if let latlng = activity.streams?.latlng, latlng.count > 1 { ActivityRouteMap(latlng: latlng) }
                        if let streams = activity.streams {
                            ForEach(ActivitySeries.kinds(in: streams), id: \.self) { ActivityStreamChart(kind: $0, streams: streams) }
                        }
                        if activity.streams?.power?.isEmpty == false || activity.streams?.heartRate?.isEmpty == false {
                            TimeInZonesCard(seconds: TrainingSummary.timeInZones(power: activity.streams?.power ?? [], ftp: training.ftp),
                                            heartRate: TrainingSummary.timeInHeartRateZones(heartRate: activity.streams?.heartRate ?? [],
                                                                                            thresholdHR: training.profile.thresholdHeartRate),
                                            period: "This ride")
                        }
                        if activity.laps.count > 1 { ActivityLapsCard(laps: activity.laps) }
                        if activity.streams == nil, activity.sport.isRide {
                            Text("\(activity.source.title) sent this ride without its streams, so there are no charts.")
                                .font(.footnote)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .padding(Theme.Spacing.lg)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                }
                .navigationTitle(activity.name)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .task(id: activityID) { stills = Self.stills(for: activityID, in: app.galleryStore) }
            } else {
                EmptyStateView(systemImage: "bicycle", title: "Activity not found", subtitle: "It was deleted since this was opened.")
            }
        }
        .background(Theme.background)
    }

    private func effort(_ activity: Activity) -> some View {
        let rating = (activity.strength?.sessionRPE ?? activity.sessionRPE).map { Int($0.rounded()) }
        let rated = training.profile.rpeCalibration == nil ? RPECalibration.ratedRides(training.activities) : nil
        return EffortRatingCard(rating: rating, isStrength: activity.strength != nil, ratedRides: rated) { rpe in
            Task { await app.rateActivity(id: activity.id, rpe: rpe) }
        }
    }

    private func header(_ activity: Activity) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("\(activity.startDate.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute())) · \(activity.source.title)"
                .uppercased())
                .font(.sectionLabel)
                .foregroundStyle(Theme.textSecondary)
            Text(activity.name).font(.pageTitle).foregroundStyle(Theme.textPrimary)
            ActivityNumbers(activity: activity)
                .padding(.top, Theme.Spacing.xs)
            if let session = activity.plannedSessionID.flatMap(training.session(id:)) {
                Label("Planned: \(session.title)", systemImage: "calendar").font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
            if let url = activity.stravaURL {
                // Strava's brand guidelines: exactly "View on Strava", in its orange, linking to the activity.
                Link("View on Strava", destination: url)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.strava)
            }
        }
    }

    /// The activity's stills with their thumbnails; at most eight small JPEGs, as the ride's summary loads them.
    static func stills(for id: String, in store: RideGalleryStore) -> [RideStill] {
        store.stills(forActivity: id).enumerated().map { k, item in
            RideStill(id: UInt32(k + 1), moment: item.moment, file: item.file,
                      thumbnail: RideGallery.thumbnail(of: item.file, width: RideGallery.thumbnailWidth))
        }
    }
}

#Preview("Activity detail") {
    let app = AppSession.preview()
    let id = app.training.activities.last { $0.streams?.power != nil }?.id ?? ""
    NavigationStack { ActivityDetailView(activityID: id) }.environment(app)
}
