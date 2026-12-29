// Domain/TrainingStore+Dashboard.swift
// Zephyr
//
// What the athlete dashboard reads: readiness, trend, totals, time in zones, records and the on-plan streak.

import Foundation
import ZephyrKit

extension TrainingStore {
    var readiness: Readiness? {
        Readiness.assess(fitnessSeries, feeling: todaysFeeling, soreness: todaysSoreness, health: todaysHealth)
    }
    /// Synced from the iPhone, so the Mac scores the same day the same way.
    var todaysHealth: [HealthMarker] { profile.healthMarkers(on: now()) }
    var todaysFeeling: Feeling? { profile.feeling(on: now()) }
    var todaysSoreness: Soreness? { profile.soreness(on: now()) }
    var fitnessTrend: FitnessTrend? { TrainingSummary.trend(fitnessSeries) }
    /// The block's next landmark for the block card: the coming recovery week or the next test.
    var nextMilestone: BlockMilestone? { BlockMilestone.next(in: plan, today: now()) }

    func totals(days: Int) -> ActivityTotals {
        let end = now()
        return TrainingSummary.totals(activities, from: end.addingTimeInterval(-Double(days) * 86_400), to: end.addingTimeInterval(1))
    }

    /// Rides without power count by the workout they were planned as, when they matched one.
    func timeInZones(days: Int) -> [Int: Int] {
        let since = now().addingTimeInterval(-Double(days) * 86_400)
        return TrainingSummary.timeInZones(activities.filter { $0.startDate >= since }, ftp: ftp) { [plan] activity in
            activity.plannedSessionID.flatMap { plan.session(id: $0) }.flatMap(\.rideTemplate).map { $0.steps(for: .indoor) }
        }
    }

    /// Rides with heart rate, against the rider's threshold HR; rides without power count here alone.
    func heartRateTimeInZones(days: Int) -> [Int: Int] {
        let since = now().addingTimeInterval(-Double(days) * 86_400)
        return TrainingSummary.timeInHeartRateZones(activities.filter { $0.startDate >= since },
                                                    thresholdHR: profile.thresholdHeartRate)
    }

    func records(days: Int = 28) -> [PowerRecord] {
        TrainingSummary.records(activities, since: now().addingTimeInterval(-Double(days) * 86_400))
    }

    /// Weeks in a row on plan, not counting the week in progress.
    var weekStreak: Int {
        let current = Calendar.training.startOfWeek(for: now())
        return TrainingSummary.streak(weeklyLoad(weeks: 26).filter { $0.start < current }.map { ($0.planned, $0.done) })
    }
}
