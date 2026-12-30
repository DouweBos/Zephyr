// Domain/AppSession+TrainingActions.swift
// Zephyr
//
// The rider's training actions that end in a toast or telemetry: FTP from a test, check-ins, shuffles, deletes, ratings.

import Foundation
import ZephyrKit

extension AppSession {
    /// From a test result: the rider's FTP becomes a fixed value, which they can hand back to the estimate in Settings.
    func setFTP(_ watts: Double) async {
        await training.updateProfile { $0.ftpOverride = watts.rounded() }
        telemetry.capture(.ftpAccepted)
        show("FTP set to \(Int(watts.rounded())) W.")
    }

    func checkIn(_ feeling: Feeling) async {
        Haptics.play(.tap)
        await training.checkIn(feeling)
    }

    func recordSoreness(_ soreness: Soreness) async {
        Haptics.play(.tap)
        await training.recordSoreness(soreness)
    }

    func shuffleToday() async {
        guard let session = training.todaysSessions.first(where: { $0.kind.isRide && $0.status == .planned }) else { return }
        await shuffle(session)
    }

    func shuffle(_ session: PlannedSession) async {
        let next = await training.shuffle(session)
        telemetry.capture(.sessionShuffled(found: next != nil))
        if let next { show("Swapped for \(next.name).") }
    }

    func deleteActivity(_ activity: Activity) async {
        await training.deleteActivity(id: activity.id)
        if training.activity(id: activity.id) == nil { show("Deleted \(activity.name).") }
    }

    func rateActivity(id: String, rpe: Int) async {
        await training.rateActivity(id: id, rpe: rpe)
        telemetry.capture(.activityRated)
        reminders.cancel(id: RatingReminder.id(for: id))
    }
}
