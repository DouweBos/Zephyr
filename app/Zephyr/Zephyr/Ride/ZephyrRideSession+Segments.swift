// Ride/ZephyrRideSession+Segments.swift
// Zephyr
//
// Segments in a ride: timing you and the group every tick, the live pass and the result for the HUD, and how an
// effort compares with your record.

import Foundation
import ZephyrKit

extension ZephyrRideSession {
    /// Seconds a result stays up: shorter in a workout, so it never sits over the next interval.
    static let resultSeconds = 8.0
    static let workoutResultSeconds = 4.0

    /// Riding a workout's intervals: segments still time, but the HUD keeps them small.
    var isInWorkout: Bool { player.map { !$0.isFinished } ?? false }

    func timeSegments(power: Double, dt: Double) {
        // Riders off the road (yet to join, or gone) aren't timed.
        let riders = group.riders.filter(\.isOnRoad).map { rider in
            SegmentTimer.Rider(id: rider.id, name: rider.name, distance: rider.isYou ? distance : rider.distance,
                               power: rider.isYou ? power : rider.power)
        }
        if let finished = segments.step(route: route, riders: riders, dt: dt, erg: isErg).last {
            segmentResult = finished
            resultShownAt = segments.time
            cue(.segmentFinish)
        }
    }

    /// The race's moves and the KOM lines ahead only when riding free, so a workout keeps the eye on its intervals; a new
    /// level or badge in any ride, through the same queue so lines never stack.
    func announce() {
        if var watch = progressWatch {
            for line in watch.update(seconds: recorder.seconds, riddenM: ridden, climbedM: climbed,
                                     segmentIDs: segments.efforts.map(\.segmentID)) {
                announcer.post(line, time: group.time)
            }
            progressWatch = watch
        }
        if isInWorkout {
            announcer.quietRace(time: group.time)
        } else {
            announcer.observe(group: group, route: route, distance: distance, time: group.time)
        }
        if announcer.current != announcement { announcement = announcer.current }
    }

    func refreshSegments() {
        let was = liveSegment?.segment.id
        liveSegment = segments.live(distance: distance)
        if let now = liveSegment?.segment.id, now != was { cue(.segmentStart) }
        guard let shown = segmentResult else { return }
        let lasts = isInWorkout ? Self.workoutResultSeconds : Self.resultSeconds
        // Riders finishing after you join its field while it's up.
        segmentResult = segments.time - resultShownAt > lasts ? nil : segments.efforts.first { $0.id == shown.id }
    }

    /// Your best on a segment before this effort: earlier rides, and earlier laps of this one.
    func previousBest(on segmentID: String, before effort: SegmentEffort? = nil) -> Double? {
        let earlier = segments.efforts.filter { $0.segmentID == segmentID && $0.startSec < (effort?.startSec ?? .infinity) }
        return (earlier.map(\.seconds) + [history.personalRecord(on: segmentID)?.effort.seconds].compactMap { $0 }).min()
    }

    /// Ahead (negative) or behind your record at this point of the pass under way.
    func ghostDelta(_ live: SegmentTimer.Live) -> Double? {
        let best = segments.efforts.filter { $0.segmentID == live.segment.id }.min { $0.seconds < $1.seconds }
        let record = history.personalRecord(on: live.segment.id)?.effort
        let ghost = [best, record].compactMap { $0 }.min { $0.seconds < $1.seconds }
        return ghost.flatMap { SegmentEffort.ghostDelta(elapsed: live.elapsed, fraction: live.fraction, splits: $0.splits) }
    }
}
