// Ride/AppSession+RideSave.swift
// Zephyr
//
// A finished ride on its way to being kept: the summary's save step for a Zephyr ride, the server's report on it, and
// keeping and uploading a ride (indoor rides go straight there).

import Foundation
import ZephyrKit

/// The server's report on the ride the summary shows.
enum RideReportState: Equatable {
    case loading
    case ready(RideReport)
    /// Offline, signed out or refused: the summary says it comes later.
    case unavailable

    var report: RideReport? {
        if case .ready(let report) = self { report } else { nil }
    }
}

/// What the rider saves a finished Zephyr ride as: its title, who sees it and which stills it keeps.
@Observable @MainActor
final class RideSaveModel {
    let activity: Activity
    let fit: Data?
    let defaultTitle: String
    private(set) var title: String
    private(set) var visibility = ActivityVisibility.public
    /// Stills the rider unticked; every still is kept until then.
    private(set) var dropped: Set<UInt32> = []
    var confirmsDiscard = false

    init(activity: Activity, fit: Data?, defaultTitle: String) {
        self.activity = activity
        self.fit = fit
        self.defaultTitle = defaultTitle
        title = defaultTitle
    }

    func setTitle(_ title: String) { self.title = title }
    func setVisibility(_ visibility: ActivityVisibility) { self.visibility = visibility }
    func keeps(_ still: RideStill) -> Bool { !dropped.contains(still.id) }

    func toggle(_ still: RideStill) {
        if dropped.contains(still.id) { dropped.remove(still.id) } else { dropped.insert(still.id) }
    }

    func askToDiscard() { confirmsDiscard = true }

    /// The title as saved: an emptied field falls back to the default.
    var savedTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? defaultTitle : trimmed
    }

    /// The activity as the rider chose to save it, with the moments of the stills kept.
    func saved(keeping stills: [RideStill]) -> Activity {
        var out = activity
        out.name = savedTitle
        out.visibility = visibility
        let kept = stills.filter(keeps).map(\.moment)
        out.stills = kept.isEmpty ? nil : kept
        return out
    }
}

extension AppSession {
    /// The default title: the route and its world; a free ride roams Aeolia, an imported route is its own island, and
    /// a workout keeps its name, as the plan knows it.
    func defaultRideTitle(_ ride: ZephyrRideSession, activity: Activity) -> String {
        if ride.workoutPart != nil { return activity.name }
        if ride.freeRide != nil { return "Free ride in Aeolia" }
        if importedRoutes.isImported(ride.route) { return ride.route.name }
        return "\(ride.route.name) in Aeolia"
    }

    /// A Zephyr ride's end: the summary shows at once with the server's report, and waits for Save before anything is kept.
    func zephyrRideFinished(_ ride: ZephyrRideSession, activity: Activity, fit: Data?) {
        lastRideChanges = []
        lastRideProgress = nil
        lastRideUpload = .unsaved
        lastRideRecords = TrainingSummary.records(training.activities.filter { $0.endDate <= activity.startDate } + [activity],
                                                  since: activity.startDate)
        rideSave = RideSaveModel(activity: activity, fit: fit, defaultTitle: defaultRideTitle(ride, activity: activity))
        askRideReport(for: activity)
    }

    func askRideReport(for activity: Activity) {
        lastRideReport = .loading
        rideReportTask = Task {
            let report = await training.rideReport(for: activity)
            lastRideReport = report.map(RideReportState.ready) ?? .unavailable
        }
    }

    /// Save: the ride under its title, visibility and kept stills, then the upload as ever.
    func saveRide() {
        guard let save = rideSave, let ride = zephyrRide else { return }
        rideSave = nil
        ride.gallery.drop(save.dropped)
        let activity = save.saved(keeping: ride.gallery.stills)
        ride.savedActivity = activity
        finishRide(activity, fit: save.fit)
    }

    /// Discard, once confirmed: nothing kept or uploaded, the stills gone with the ride.
    func discardRide() {
        guard rideSave != nil, let ride = zephyrRide else { return }
        rideSave = nil
        ride.savedActivity = nil
        ride.savedFIT = nil
        closeZephyrRide()
    }

    /// Kept here at once, so the summary shows offline; the backend scores it and replans behind it (`rideUpload`).
    func finishRide(_ activity: Activity, fit: Data?) {
        rideEnded(kind: telemetryKind(of: activity), saved: true, seconds: activity.durationSec)
        account.queueFIT(fit, for: activity)
        training.keepLocally(activity)
        lastRideChanges = []
        lastRideProgress = nil
        let ride = zephyrRide.flatMap { $0.savedActivity?.id == activity.id ? $0 : nil }
        ride?.gallery.keep(for: activity.id)
        // XP, levels, badges and the session's verdict are the backend's answer to the upload; offline they come later.
        lastRideUpload = .sending
        rideUpload = Task {
            let before = training.lastChanges
            let sent = await training.send(.activity(activity))
            lastRideChanges = training.lastChanges != before ? training.lastChanges : []
            lastRideUpload = sent ? .saved : .waiting
            guard sent else { return }
            // The judged ride's report, its load rescored by the server.
            if ride != nil { askRideReport(for: training.activities.first { $0.id == activity.id } ?? activity) }
            guard let progress = training.rideProgress[activity.id] else { return }
            lastRideProgress = progress
            ride?.galleryProgress(progress)
        }
        lastRideRecords = TrainingSummary.records(training.activities.filter { $0.id == activity.id || $0.endDate <= activity.startDate },
                                                  since: activity.startDate)
        Haptics.play(.success)
        show("Ride saved. \(Int(activity.tss ?? 0)) TSS.")
    }
}
