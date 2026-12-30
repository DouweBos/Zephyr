// Ride/ZephyrRideSession+Segments.swift
// Zephyr
//
// Segments in a ride as the HUD shows them: the engine times you and the group; this compares an effort with your record.

import Foundation
import ZephyrKit

extension ZephyrRideSession {
    /// Riding a workout's intervals: segments still time, but the HUD keeps them small.
    var isInWorkout: Bool { isRidingWorkout }

    /// Your best on a segment before this effort: earlier rides, and earlier laps of this one.
    func previousBest(on segmentID: String, before effort: SegmentEffort? = nil) -> Double? {
        let earlier = efforts.filter { $0.segmentID == segmentID && $0.startSec < (effort?.startSec ?? .infinity) }
        return (earlier.map(\.seconds) + [history.personalRecord(on: segmentID)?.effort.seconds].compactMap { $0 }).min()
    }

    /// Ahead (negative) or behind your record at this point of the pass under way.
    func ghostDelta(_ live: SegmentTimer.Live) -> Double? {
        let best = efforts.filter { $0.segmentID == live.segment.id }.min { $0.seconds < $1.seconds }
        let record = history.personalRecord(on: live.segment.id)?.effort
        let ghost = [best, record].compactMap { $0 }.min { $0.seconds < $1.seconds }
        return ghost.flatMap { SegmentEffort.ghostDelta(elapsed: live.elapsed, fraction: live.fraction, splits: $0.splits) }
    }
}
