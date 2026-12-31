// Ride/Engine/EngineRide.swift
// Zephyr
//
// The ride engine's ride (ride_session_*): it runs a Zephyr Ride at 20 Hz from the trainer link's readings and the
// rider's controls, and says what the ride shows, what happened and what to keep. The app's session is a view of it.

import Foundation
import OSLog
import RideEngineC
import ZephyrKit

@MainActor
final class EngineRide {
    private static let log = Logger(subsystem: "dev.houwert.zephyr", category: "RideEngine")
    let handle: OpaquePointer

    /// A ride from its setup (see ride_session_create); nil, logged, when the engine refuses it.
    init?(setup: [String: Any]) {
        var setup = setup
        let route = setup["route"] as? EngineRoutes.RawJSON
        if route != nil { setup["route"] = nil }
        guard let data = try? JSONSerialization.data(withJSONObject: setup), let rest = String(data: data, encoding: .utf8),
              let handle = ride_session_create(route.map { #"{"route":"# + $0.text + "," + rest.dropFirst() } ?? rest) else {
            Self.lastError = String(cString: ride_session_error())
            return nil
        }
        self.handle = handle
    }

    deinit {
        ride_session_destroy(handle)
    }

    static var lastError = ""

    func advance(dt: Double, link: TrainerLink, trainerNow: TimeInterval, unix: TimeInterval) {
        ride_session_advance(handle, link.handle, dt, trainerNow, unix)
    }

    var numbers: RideSessionNumbers {
        var out = RideSessionNumbers()
        ride_session_numbers(handle, &out)
        return out
    }

    /// One control, `["do": "skip"]`; false (and logged by the caller) when the engine refused it.
    @discardableResult
    func command(_ command: [String: Any], unix: TimeInterval = Date.now.timeIntervalSince1970) -> Bool {
        guard let data = try? JSONSerialization.data(withJSONObject: command), let text = String(data: data, encoding: .utf8) else {
            return false
        }
        guard ride_session_command(handle, text, unix) == 0 else {
            Self.lastError = String(cString: ride_session_error())
            return false
        }
        return true
    }

    private func data(_ p: UnsafePointer<CChar>?) -> Data {
        p.map { Data(String(cString: $0).utf8) } ?? Data()
    }

    func status() -> RideStatus? {
        do {
            return try JSONDecoder().decode(RideStatus.self, from: data(ride_session_status(handle)))
        } catch {
            Self.log.error("The ride engine's status didn't decode: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    func takeEvents() -> [[String: Any]] {
        (try? JSONSerialization.jsonObject(with: data(ride_session_take_events(handle)))) as? [[String: Any]] ?? []
    }

    func recording(from: Int) -> RideRecording? {
        try? JSONDecoder().decode(RideRecording.self, from: data(ride_session_recording(handle, from)))
    }

    /// The ride as it stands, as the engine's JSON for a resume.
    func checkpoint() -> String {
        String(decoding: data(ride_session_checkpoint(handle)), as: UTF8.self)
    }

    /// The saved ride's FIT file; nil before it's saved.
    func fit(utcOffset: Int = TimeZone.current.secondsFromGMT()) -> Data? {
        var bytes: UnsafePointer<UInt8>?
        let count = ride_session_fit(handle, Int32(utcOffset), &bytes)
        guard count > 0, let bytes else { return nil }
        return Data(bytes: bytes, count: count)
    }
}

/// The recording's seconds from `from` on.
struct RideRecording: Decodable {
    var from: Int
    var time: [Int]
    var power: [Double]
    var heartRate: [Double]
    var cadence: [Double]
    var distance: [Double]
    var altitude: [Double]
    var start: Double
}

/// What the ride shows, as ride_session_status answers.
struct RideStatus: Decodable {
    struct WorkoutPartStatus: Decodable, Equatable {
        var id: String
        var name: String
        var sessionID: String?
        var startSec: Int
        var endSec: Int?
    }

    struct Live: Decodable {
        var segment: SegmentRef
        var elapsed: Double
        var metresToGo: Double
        var fraction: Double
        var field: [FieldTime]
    }

    struct SegmentRef: Decodable { var id: String }

    /// A drawn rider: slot k of `riders` is the world's rider k + 1.
    struct Bot: Decodable, Equatable {
        var id: Int
        var name: String
        var country: String?
        var wattsPerKg: Double
        var inGroup: Bool?
    }

    /// An event's group ride leader, shown as a pacer's group is.
    struct Leader: Decodable {
        var name: String
        var wattsPerKg: Double
        var gapSeconds: Double

        var group: PacerGroupStatus {
            PacerGroupStatus(pacerId: 0, name: name, wattsPerKg: wattsPerKg, gapSeconds: gapSeconds, isIn: abs(gapSeconds) <= 2.5)
        }
    }

    struct Course: Decodable {
        struct Gate: Decodable {
            var arch: String
            var metres: Double
        }

        var gates: [Gate]
        var pen: [Double]?

        var layout: EventCourseLayout {
            let arches: [String: EventCourseLayout.Arch] = ["start": .start, "finish": .finish, "startFinish": .startFinish]
            return EventCourseLayout(gates: gates.compactMap { g in arches[g.arch].map { .init(arch: $0, metres: g.metres) } },
                                     pen: pen.flatMap { $0.count == 2 ? $0[0]...$0[1] : nil })
        }
    }

    struct Announcement: Decodable, Equatable {
        var kind: String
        var message: String
        var level: Int?
        var unlock: String?
        /// The world's rider it's about, for a thumbs-up given back.
        var rider: Int?
    }

    var phase: String
    var isPaused: Bool
    var penSeconds: Double?
    var standings: [GroupStanding]
    /// The pacer's group you're in or the nearest pacer, or an event's group ride leader.
    var pacerGroup: PacerGroupStatus?
    var ridingOnAeolia: Int?
    var groupTimes: [PacerGroupTime]
    var player: WorkoutPlayer?
    var playerState: PlayerState?
    var intervalAverage: Double?
    var workoutPart: WorkoutPartStatus?
    var isRidingWorkout: Bool
    var isErg: Bool
    var feel: TrainerFeel
    var gear: Int
    var shownGear: Int?
    var canShift: Bool
    var ridesTheRoad: Bool
    var lapCount: Int
    var liveSegment: Live?
    /// Ahead (negative) or behind your best's ghost in the pass under way, in seconds.
    var ghostGap: Double?
    var headToHead: SegmentHeadToHead?
    var segmentResult: SegmentEffort?
    var segmentPlace: SegmentPlace?
    var efforts: [SegmentEffort]
    var announcement: Announcement?
    var racePosition: RacePosition?
    var lineBanner: LineResult?
    var fence: FenceStatus?
    var catchUp: CatchUpStatus?
    var eventFinishedSec: Int?
    var eventResult: EventResult?
    var eventLeftSec: Int?
    var rivalIDs: [Int]
    var rivalPicks: RivalPicks?
    var rivalDistances: [Double]
    var riders: [Bot?]
    var course: EventCourseLayout?
    var riderCount: Int
    var packDistances: [Double]
    var category: RaceCategory?
    var startDistance: Double
    var canWatch: Bool
    var isWatching: Bool
    var watchedRiderID: Int?
    var watchStatus: RaceWatchStatus?
    var raceIsOver: Bool
    var draftWatts: Double
    var revision: Int

    /// The player's numbers the engine works out, beside the player itself.
    struct PlayerState: Decodable, Equatable {
        var currentIndex: Int?
        var targetWatts: Int?
        var ergWatts: Int?
        var isFinished: Bool
    }

    enum CodingKeys: String, CodingKey {
        case phase, isPaused, penSeconds, standings, partner, pacerGroup, ridingOnAeolia, groupTimes, player, intervalAverage, workoutPart
        case isRidingWorkout, isErg, feel, gear, shownGear, canShift, ridesTheRoad, lapCount, liveSegment, ghostGap, segmentResult
        case headToHead, segmentPlace
        case efforts, announcement, racePosition, lineBanner, fence, catchUp, eventFinishedSec, eventResult, eventLeftSec
        case rivalIDs, rivalPicks, rivalDistances, riders, course, riderCount, packDistances, category
        case startDistance, canWatch, isWatching, watchedRiderID, watchStatus
        case raceIsOver, draftWatts, revision
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        phase = try c.decode(String.self, forKey: .phase)
        isPaused = try c.decode(Bool.self, forKey: .isPaused)
        penSeconds = try c.decodeIfPresent(Double.self, forKey: .penSeconds)
        standings = try c.decode([GroupStanding].self, forKey: .standings)
        pacerGroup = try c.decodeIfPresent(PacerGroupStatus.self, forKey: .pacerGroup)
            ?? c.decodeIfPresent(Leader.self, forKey: .partner)?.group
        ridingOnAeolia = try c.decodeIfPresent(Int.self, forKey: .ridingOnAeolia)
        groupTimes = try c.decodeIfPresent([PacerGroupTime].self, forKey: .groupTimes) ?? []
        player = try c.decodeIfPresent(WorkoutPlayer.self, forKey: .player)
        intervalAverage = try c.decodeIfPresent(Double.self, forKey: .intervalAverage)
        playerState = try c.decodeIfPresent(PlayerState.self, forKey: .player)
        workoutPart = try c.decodeIfPresent(WorkoutPartStatus.self, forKey: .workoutPart)
        isRidingWorkout = try c.decode(Bool.self, forKey: .isRidingWorkout)
        isErg = try c.decode(Bool.self, forKey: .isErg)
        feel = try c.decode(TrainerFeel.self, forKey: .feel)
        gear = try c.decode(Int.self, forKey: .gear)
        shownGear = try c.decodeIfPresent(Int.self, forKey: .shownGear)
        canShift = try c.decode(Bool.self, forKey: .canShift)
        ridesTheRoad = try c.decode(Bool.self, forKey: .ridesTheRoad)
        lapCount = try c.decode(Int.self, forKey: .lapCount)
        liveSegment = try c.decodeIfPresent(Live.self, forKey: .liveSegment)
        ghostGap = try c.decodeIfPresent(Double.self, forKey: .ghostGap)
        segmentResult = try c.decodeIfPresent(SegmentEffort.self, forKey: .segmentResult)
        headToHead = try c.decodeIfPresent(SegmentHeadToHead.self, forKey: .headToHead)
        segmentPlace = try c.decodeIfPresent(SegmentPlace.self, forKey: .segmentPlace)
        efforts = try c.decode([SegmentEffort].self, forKey: .efforts)
        announcement = try c.decodeIfPresent(Announcement.self, forKey: .announcement)
        racePosition = try c.decodeIfPresent(RacePosition.self, forKey: .racePosition)
        lineBanner = try c.decodeIfPresent(LineResult.self, forKey: .lineBanner)
        fence = try c.decodeIfPresent(FenceStatus.self, forKey: .fence)
        catchUp = try c.decodeIfPresent(CatchUpStatus.self, forKey: .catchUp)
        eventFinishedSec = try c.decodeIfPresent(Int.self, forKey: .eventFinishedSec)
        eventResult = try c.decodeIfPresent(EventResult.self, forKey: .eventResult)
        eventLeftSec = try c.decodeIfPresent(Int.self, forKey: .eventLeftSec)
        rivalIDs = try c.decode([Int].self, forKey: .rivalIDs)
        rivalPicks = try c.decodeIfPresent(RivalPicks.self, forKey: .rivalPicks)
        rivalDistances = try c.decode([Double].self, forKey: .rivalDistances)
        riders = try c.decode([Bot?].self, forKey: .riders)
        course = try c.decodeIfPresent(Course.self, forKey: .course)?.layout
        riderCount = try c.decode(Int.self, forKey: .riderCount)
        packDistances = try c.decode([Double].self, forKey: .packDistances)
        category = try c.decodeIfPresent(RaceCategory.self, forKey: .category)
        startDistance = try c.decode(Double.self, forKey: .startDistance)
        canWatch = try c.decode(Bool.self, forKey: .canWatch)
        isWatching = try c.decode(Bool.self, forKey: .isWatching)
        watchedRiderID = try c.decodeIfPresent(Int.self, forKey: .watchedRiderID)
        watchStatus = try c.decodeIfPresent(RaceWatchStatus.self, forKey: .watchStatus)
        raceIsOver = try c.decode(Bool.self, forKey: .raceIsOver)
        draftWatts = try c.decode(Double.self, forKey: .draftWatts)
        revision = try c.decode(Int.self, forKey: .revision)
    }
}
