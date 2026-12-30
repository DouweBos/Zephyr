// Domain/TrainingStore+Dashboard.swift
// Zephyr
//
// What the athlete dashboard reads, as the backend computed it: readiness, trend, totals, time in zones, records and the
// on-plan streak.

import Foundation
import ZephyrKit

extension TrainingStore {
    /// Today's readiness from the backend; nil once its answer is from another day.
    var readiness: Readiness? {
        guard let answer = todayAnswer, answer.date == ISO8601.day(now()) else { return nil }
        return answer.readiness
    }
    /// From the iPhone through the backend, so the Mac shows the same day's markers.
    var todaysHealth: [HealthMarker] { profile.healthMarkers(on: now()) }
    var todaysFeeling: Feeling? { profile.feeling(on: now()) }
    var todaysSoreness: Soreness? { profile.soreness(on: now()) }
    var fitnessTrend: FitnessTrend? { progress?.trend }
    /// The block's next landmark for the block card: the coming recovery week or the next test.
    var nextMilestone: BlockMilestone? { todayAnswer?.block }

    /// The last 7, 28 or 365 days.
    func totals(days: Int) -> ActivityTotals { progress?.totalsByDays[String(days)] ?? ActivityTotals() }

    /// The last 28 days; rides without power count by the workout they were planned as, when they matched one.
    var timeInZones: [Int: Int] { (progress?.zones28 ?? [:]).mapValues { Int($0.rounded()) } }

    /// The last 28 days of rides with heart rate, against the rider's threshold HR.
    var heartRateTimeInZones: [Int: Int] { (progress?.heartRateZones28 ?? [:]).mapValues { Int($0.rounded()) } }

    /// Durations whose best of the last 28 days beats everything before.
    var records: [PowerRecord] { progress?.records28 ?? [] }

    /// Weeks in a row on plan, not counting the week in progress.
    var weekStreak: Int { progress?.weekStreak ?? 0 }
}
