// Ride/ZephyrRideSession+Segments.swift
// Zephyr
//
// Segments in a ride as the HUD shows them: the engine times you and the group and replays your best as a ghost from
// the server's segment results (the app's cached copy offline); this compares an effort with your record.

import Foundation
import ZephyrKit

/// The server's side of your segment results, as the app wires it to the ride.
struct SegmentResultsLink {
    var fetch: () async -> SegmentsAnswer?
    /// The last answer, kept for offline rides.
    var cached: () -> SegmentsAnswer?
    var keep: (SegmentsAnswer) -> Void
}

extension ZephyrRideSession {
    /// Riding a workout's intervals: segments still time, but the HUD keeps them small.
    var isInWorkout: Bool { isRidingWorkout }

    /// Your best on a segment before this effort: earlier rides, and earlier laps of this one.
    func previousBest(on segmentID: String, before effort: SegmentEffort? = nil) -> Double? {
        let earlier = efforts.filter { $0.segmentID == segmentID && $0.startSec < (effort?.startSec ?? .infinity) }
        return (earlier.map(\.seconds) + [history.personalRecord(on: segmentID)?.effort.seconds].compactMap { $0 }).min()
    }

    /// Ahead (negative) or behind your best's ghost at this point of the pass under way, as the engine has it.
    func ghostDelta(_ live: SegmentTimer.Live) -> Double? {
        ghostGap
    }

    /// The pass under way, its ghost and head-to-head, and the result at the line, as the engine's status says.
    func applySegments(_ s: RideStatus) {
        liveSegment = s.liveSegment.flatMap { live in
            route.segments.first { $0.segment.id == live.segment.id }.map {
                SegmentTimer.Live(segment: $0.segment, elapsed: live.elapsed, metresToGo: live.metresToGo, fraction: live.fraction,
                                  field: live.field)
            }
        }
        ghostGap = s.ghostGap
        headToHead = s.headToHead
        segmentResult = s.segmentResult
        segmentPlace = s.segmentPlace
    }

    /// Hands the engine your segment results: the cached copy at once, then the server's when it answers.
    func followSegmentResults(_ link: SegmentResultsLink) {
        if let cached = link.cached() { serveSegmentResults(cached) }
        Task { [weak self] in
            guard let fresh = await link.fetch() else { return }
            link.keep(fresh)
            self?.serveSegmentResults(fresh)
        }
    }

    func serveSegmentResults(_ answer: SegmentsAnswer) {
        guard let data = try? JSONEncoder().encode(answer.segments), let segments = try? JSONSerialization.jsonObject(with: data) else { return }
        command(["do": "segments", "segments": segments])
    }
}

/// Your segment results kept in the rider's defaults, for a ride with no connection.
enum SegmentResultsCache {
    static let key = "ZephyrSegmentResults"

    static func load(from defaults: UserDefaults) -> SegmentsAnswer? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(SegmentsAnswer.self, from: $0) }
    }

    static func save(_ answer: SegmentsAnswer, in defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(answer) { defaults.set(data, forKey: key) }
    }
}
