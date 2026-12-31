// Ride/ZephyrRideSession+Engine.swift
// Zephyr
//
// What the ride engine starts a ride from (the route as data, the rider, the workout, a pacer, an event, the trainer
// feel, the landmarks a scenic still can frame, a checkpoint), and what the app does with what it says happened.

import Foundation
import RideEngineC
import ZephyrKit

extension ZephyrRideSession {
    static func setup(route: Route, startM: Double, ftp: Double, profile: AthleteProfile, template: WorkoutTemplate? = nil,
                      session: PlannedSession? = nil, pacer: Pacer? = nil, day: Date, event: RideEvent? = nil,
                      feel: TrainerFeel = .standard, worldReady: Bool = true, restore: String? = nil,
                      bike: RideBike? = nil) -> [String: Any] {
        var setup: [String: Any] = [
            "route": EngineRoutes.rideJSON(for: route), "startM": startM, "ftp": ftp, "kg": profile.weightKg,
            "thresholdHR": Double(profile.thresholdHeartRate ?? 0), "day": Int(day.timeIntervalSinceReferenceDate / 86400),
            "worldReady": worldReady, "scenery": scenery
        ]
        if let feel = json(feel) { setup["feel"] = feel }
        setup["bike"] = bike.map { ["cdaDelta": $0.cdaDelta, "kg": $0.kg] }
        if let template { setup["workout"] = workout(template, session: session) }
        // Outside an event Aeolia's other riders ride round you; a pacer start begins in that pacer's group.
        if event == nil {
            setup["worldRiders"] = true
            if let pacer { setup["pacer"] = pacer.id }
        }
        if let event {
            var e: [String: Any] = ["id": event.id, "kind": event.kind.rawValue, "name": event.name, "laps": event.laps,
                                    "fieldSize": event.fieldSize, "routeID": event.routeID,
                                    "start": event.start.timeIntervalSinceReferenceDate]
            if let band = event.band { e["band"] = [band.lowerBound, band.upperBound] }
            if let finish = event.finish { e["finish"] = finish.rawValue }
            if let id = event.workoutID {
                e["workoutID"] = id
                if let t = WorkoutLibrary.template(id: id) {
                    setup["eventWorkout"] = [t.durationMinutes(for: .indoor), t.intensityFactor(for: .indoor)] as [Any]
                }
            }
            setup["event"] = e
        }
        if let restore, let data = restore.data(using: .utf8), let checkpoint = try? JSONSerialization.jsonObject(with: data) {
            setup["restore"] = checkpoint
        }
        return setup
    }

    /// A workout as the engine rides it: its expanded indoor steps, whether a test ends on failure, its planned load.
    static func workout(_ t: WorkoutTemplate, session: PlannedSession?) -> [String: Any] {
        var w: [String: Any] = ["id": t.id, "name": t.name, "steps": json(t.steps(for: .indoor)) ?? [],
                                "endsOnFailure": t.test?.endsOnFailure == true]
        w["plannedTSS"] = session?.plannedTSS ?? t.tss(for: .indoor)
        if let id = session?.id { w["sessionID"] = id }
        return w
    }

    static func json<T: Encodable>(_ value: T) -> Any? {
        (try? JSONEncoder().encode(value)).flatMap { try? JSONSerialization.jsonObject(with: $0, options: .fragmentsAllowed) }
    }

    /// The island's landmarks a scenic still can frame: the mills, lighthouse, belfry, chapels, beacon, fort, refuge,
    /// market hall and the harbour's boats.
    static let scenery: [[String: Any]] = {
        let kinds: Set<Landmark.Kind> = [.windmill, .lighthouse, .belfry, .chapel, .beacon, .fort, .refuge, .marketHall, .boat]
        return Landmark.aeolia.filter { kinds.contains($0.kind) }.map { ["name": $0.name, "x": $0.x, "y": $0.y] }
    }()

    /// What happened since the last frame: the start, chimes, shifts, stills, checkpoints and the finish.
    func handle(_ events: [[String: Any]]) {
        for event in events {
            switch event["type"] as? String {
            case "started": onStart()
            case "cue": Self.cues[event["cue"] as? String ?? ""].map(cue)
            case "shifted": onShift(event["up"] as? Bool ?? true)
            case "still": still(event)
            case "checkpoint": onCheckpoint((event["checkpoint"] as? [String: Any]).map { checkpoint($0) })
            case "finished": finished(event["summary"] as? [String: Any])
            default: break
            }
        }
    }

    private func still(_ event: [String: Any]) {
        guard let moment = (event["moment"] as? [String: Any]).flatMap(Self.moment) else { return }
        let kept = (event["kept"] as? [[String: Any]] ?? []).compactMap(Self.moment)
        gallery.take(moment, keeping: kept)
    }

    private static let cues: [String: SoundCue] = ["intervalChange": .intervalChange, "segmentStart": .segmentStart,
                                                   "segmentFinish": .segmentFinish]

    static func moment(_ json: [String: Any]) -> RideMoment? {
        (try? JSONSerialization.data(withJSONObject: json)).flatMap { try? JSONDecoder().decode(RideMoment.self, from: $0) }
    }

    /// The ride's end: the trainer released, and the activity saved from the engine's summary when it's long enough.
    private func finished(_ summary: [String: Any]?) {
        setCleanView(false)
        fan?.rideEnded()
        stopTicking()
        refreshStreams()
        guard let summary, let data = try? JSONSerialization.data(withJSONObject: summary),
              let done = try? JSONDecoder().decode(EngineSummary.self, from: data) else { return }
        var activity = done.activity(sessionID: plannedSession?.id ?? eventSession?.id)
        if freeRide == nil {
            activity.routeID = route.id
            activity.routeStartM = startDistance
        }
        activity.workoutID = workoutPart?.template.id
        activity.bike = bike?.claim
        activity.eventResult = done.eventResult
        if !done.segmentEfforts.isEmpty { activity.segmentEfforts = done.segmentEfforts }
        if eventSession != nil, workoutPart == nil, eventLeftSec != nil { activity.sessionTSS = done.sessionTSS }
        // The engine's compliance, session load and segment times are provisional: the backend judges the ride again.
        if let part = workoutPart {
            activity.sessionTSS = done.sessionTSS
            compliance = done.compliance
            if part.session != nil { activity.compliance = done.compliance }
            if let test = part.template.test { score(test, part: part) }
        }
        powerHistogram = done.powerHistogram
        savedActivity = activity
        savedFIT = engine.fit()
        onFinish(activity, savedFIT)
    }

    /// A fitness test's numbers from its part of the ride, and the FTP (and threshold heart rate) it points to.
    private func score(_ test: FitnessTest, part: WorkoutPart) {
        let span = (part.startSec..<(part.endSec ?? recorder.seconds)).clamped(to: 0..<recorder.seconds)
        let power = Array(recorder.power[span]), heart = Array(recorder.heartRate[span])
        testResults = test.results(from: power, weightKg: profile.weightKg, heartRate: heart)
        suggestedFTP = test.ftp(from: power)
        suggestedThresholdHR = test.thresholdHeartRate(power: power, heartRate: heart)
    }
}

/// The finished ride as the engine's summary gives it.
struct EngineSummary: Decodable {
    struct EngineActivity: Decodable {
        struct Best: Decodable {
            var seconds: Int
            var watts: Double
        }

        var name: String
        var start: Double
        var durationSec: Int
        var movingSec: Int?
        var distanceM: Double?
        var elevationM: Double?
        var avgPower: Double?
        var normalizedPower: Double?
        var avgHeartRate: Double?
        var maxHeartRate: Double?
        var avgCadence: Double?
        var kilojoules: Double?
        var streams: ActivityStreams?
        var laps: [Lap]
        var tss: Double?
        var meanMax: [Best]?
        var gearChanges: [GearChange]?
        var powerSource: PowerSource?
        var devices: [RideDevice]?
    }

    var activity: EngineActivity
    var sessionTSS: Double?
    var sessionID: String?
    var workoutID: String?
    var compliance: WorkoutCompliance?
    var segmentEfforts: [SegmentEffort]
    var eventResult: EventResult?
    var powerHistogram: PowerHistogram?

    func activity(sessionID: String?) -> Activity {
        let a = activity
        var out = Activity(id: "zephyr-\(UUID().uuidString)", source: .zephyr, name: a.name, sport: .virtualRide,
                           startDate: Date(timeIntervalSince1970: a.start), durationSec: a.durationSec, movingSec: a.movingSec,
                           distanceM: a.distanceM, elevationM: a.elevationM, avgPower: a.avgPower, normalizedPower: a.normalizedPower,
                           avgHeartRate: a.avgHeartRate, maxHeartRate: a.maxHeartRate, avgCadence: a.avgCadence,
                           kilojoules: a.kilojoules, streams: a.streams, laps: a.laps, tss: a.tss,
                           meanMax: a.meanMax.map { Dictionary($0.map { ($0.seconds, $0.watts) }, uniquingKeysWith: max) },
                           plannedSessionID: sessionID)
        out.gearChanges = a.gearChanges
        out.powerSource = a.powerSource
        out.devices = a.devices
        return out
    }
}
