import Foundation
import Testing
@testable import ZephyrKit

/// A scripted Zephyr Ride from the first pedal stroke to the saved activity and its FIT file.
struct SimRideScenario {
  static let trainer = PowerSource(kind: .trainer, name: "KICKR CORE 1A2B")
  static let start = 1_767_261_600.0

  var name: String
  var routeID: String
  var startM = 0.0
  var kg = 75.0
  var ftp = 260.0
  var thresholdHR = 170
  var template: WorkoutTemplate?
  var sessionID: String?
  var later: WorkoutTemplate?
  var partner: PacePartner?
  var event: RideEvent?
  var eventSessionID: String?
  var feel = TrainerFeel.standard
  var seconds: Int
  var every = 20
  /// `[second, watts]`, each holding until the next, with a wobble on non-zero watts.
  var script: [[Double]]
  var actions: [(Int, String)] = []

  static let day = Date(timeIntervalSince1970: start)

  func metrics(at t: Double) -> (Double?, Double?, Double?) {
    let w = SimGroupScenario.watts(script, at: t)
    return (w, w > 0 ? 80 + 10 * sin(t * 0.37) : nil, (100 + w * 0.25 + 5 * sin(t * 0.05)).rounded())
  }

  static func workout(_ t: WorkoutTemplate?, session: String?) -> [String: AnyEncodable]? {
    t.map { goldenObject(["id": $0.id, "name": $0.name, "steps": $0.steps(for: .indoor), "endsOnFailure": $0.test?.endsOnFailure == true,
                          "plannedTSS": $0.tss(for: .indoor), "sessionID": session]) }
  }

  func input() -> [String: AnyEncodable] {
    var o = goldenObject([
      "route": routeID, "startM": startM, "kg": kg, "ftp": ftp, "thresholdHR": Double(thresholdHR),
      "day": Int(Self.day.timeIntervalSinceReferenceDate / 86400), "start": Self.start, "feel": feel, "seconds": seconds,
      "every": every, "script": script, "actions": actions.map { [AnyEncodable($0.0), AnyEncodable($0.1)] },
      "workout": Self.workout(template, session: sessionID), "later": Self.workout(later, session: nil),
      "eventSessionID": eventSessionID,
    ])
    if let partner {
      o["partner"] = AnyEncodable(goldenObject(["pace": partner.pace.rawValue, "wattsPerKg": partner.wattsPerKg,
                                                "isWorkoutTarget": partner.isWorkoutTarget]))
    }
    if let event {
      var e = goldenObject(["id": event.id, "kind": event.kind.rawValue, "name": event.name, "laps": event.laps,
                            "fieldSize": event.fieldSize, "routeID": event.routeID, "start": 0.0])
      if let band = event.band { e["band"] = AnyEncodable([band.lowerBound, band.upperBound]) }
      o["event"] = AnyEncodable(e)
    }
    return o
  }

  func run() -> [String: AnyEncodable] {
    var profile = AthleteProfile()
    profile.weightKg = kg
    profile.thresholdHeartRateOverride = thresholdHR
    let ride = SimRide(route: SimRouteGoldenTests.route(routeID), startM: startM, ftp: ftp, profile: profile, day: Self.day,
                       template: template, sessionID: sessionID, partner: partner, event: event, eventSessionID: eventSessionID, feel: feel)
    var clock = 0.0, rows: [[[AnyEncodable]]] = [], snapshots: [[String: AnyEncodable]] = []
    (ride.power, ride.cadence, ride.heartRate) = metrics(at: 0)
    ride.start(now: clock, at: Date(timeIntervalSince1970: Self.start))
    for tick in 0..<(seconds * 20) {
      clock += 0.05
      (ride.power, ride.cadence, ride.heartRate) = metrics(at: Double(tick) / 20)
      ride.tick(dt: 0.05, now: clock)
      guard tick % 20 == 19 else { continue }
      let second = (tick + 1) / 20
      for (at, action) in actions where at == second { ride.act(action, later: later) }
      rows.append(ride.commands.map(SimDirectorGoldenTests.command))
      ride.commands = []
      guard second % every == 0 else { continue }
      snapshots.append(goldenObject([
        "t": second, "you": [ride.distance, ride.speed, ride.climbed, ride.draft], "displayPower": ride.displayPower,
        "recorded": ride.recorder.seconds, "laps": ride.lapMarks, "gear": ride.gears.gear, "paused": ride.isPaused,
        "player": ride.player.map { [Double($0.position), Double($0.currentIndex ?? -1), Double($0.ergWatts ?? -1), $0.intensity] },
        "partner": ride.group.partnerStatus, "eventLaps": ride.eventLapsMarked, "finishedSec": ride.eventFinishedSec,
        "leftSec": ride.eventLeftSec,
      ]))
    }
    let done = ride.finish()
    rows.append(ride.commands.map(SimDirectorGoldenTests.command))
    var output = goldenObject(["commands": rows, "snapshots": snapshots, "efforts": ride.segments.efforts.count])
    if let (a, sessionTSS, compliance) = done {
      output["activity"] = AnyEncodable(goldenObject([
        "name": a.name, "durationSec": a.durationSec, "movingSec": a.movingSec, "distanceM": a.distanceM, "elevationM": a.elevationM,
        "avgPower": a.avgPower, "normalizedPower": a.normalizedPower, "avgHeartRate": a.avgHeartRate, "maxHeartRate": a.maxHeartRate,
        "avgCadence": a.avgCadence, "kilojoules": a.kilojoules, "tss": a.tss,
        "laps": a.laps.map { [AnyEncodable($0.startSec), AnyEncodable($0.durationSec), AnyEncodable($0.avgPower), AnyEncodable($0.avgHeartRate)] },
        "gearChanges": a.gearChanges, "sessionTSS": sessionTSS,
        "compliance": compliance.map { c in goldenObject([
          "intervals": c.intervals.map { [Double($0.index), Double($0.seconds), $0.averageWatts, $0.targetWatts, $0.allOut ? 1 : 0] },
          "loadRatio": c.loadRatio, "plannedTSS": c.plannedTSS, "actualTSS": c.actualTSS,
          "timeInZone": c.timeInZone.sorted { $0.key < $1.key }.map { [$0.key, $0.value] },
        ]) },
        "result": event.flatMap { ride.group.eventResult(eventID: $0.id, fieldSize: ride.group.riders.count) },
      ]))
      output["fit"] = AnyEncodable(FITEncoder.encode(a).map { String(format: "%02x", $0) }.joined())
    }
    return output
  }
}

struct SimRideGoldenTests {
  init() { TestCatalog.load() }

  static var scenarios: [SimRideScenario] {
    let all = WorkoutLibrary.all
    let vo2 = all.first { $0.category == .vo2max }!
    let endurance = all.first { $0.category == .endurance && (40...75).contains($0.durationMinutes(for: .indoor)) }!
    let short = all.filter { $0.category != .endurance && $0.test == nil }.min { $0.durationMinutes(for: .indoor) < $1.durationMinutes(for: .indoor) }!
    let race = SimGroupGoldenTests.event(.race, "harbour-crit", laps: 3, field: 20)
    let group = SimGroupGoldenTests.event(.groupRide, "polder-classic", laps: 1, field: 18, band: 2.0...2.5)
    let vo2Seconds = WorkoutPlayer(template: vo2, ftp: 260, variant: .indoor).totalSec
    return [
      SimRideScenario(name: "workout-col", routeID: "col-du-vent", startM: 1200, template: vo2, sessionID: "session-1",
                      seconds: vo2Seconds + 120, script: [[0, 150], [600, 260], [900, 330], [1400, 200], [2000, 280]],
                      actions: [(200, "up"), (260, "down"), (400, "erg"), (500, "erg"), (700, "skip"), (900, "extend"),
                                (1000, "lap"), (1100, "pause"), (1130, "pause"), (1300, "shift:up")]),
      SimRideScenario(name: "free-shifting", routeID: "harbour-crit", kg: 68, ftp: 290, later: short,
                      feel: TrainerFeel(difficulty: 0.8, virtualShifting: true), seconds: 1500,
                      script: [[0, 200], [250, 310], [700, 0], [730, 240]],
                      actions: [(30, "shift:up"), (31, "shift:up"), (90, "shift:down"), (150, "lap"), (300, "workout"),
                                (310, "shift:up"), (900, "drop"), (950, "shift:down"), (1000, "difficulty:0.3"), (1200, "lap")]),
      SimRideScenario(name: "partner-workout", routeID: "polder-classic", template: endurance,
                      partner: PacePartner.partners(ftp: 260, kg: 75).first { $0.pace == .endurance }, seconds: 900,
                      script: [[0, 180], [300, 220], [600, 150]], actions: [(450, "partner:tempo"), (500, "erg")]),
      SimRideScenario(name: "race", routeID: "harbour-crit", event: race, seconds: 1600, every: 30,
                      script: [[0, 290], [700, 340], [1100, 310]], actions: [(5, "rival:3"), (600, "lap")]),
      SimRideScenario(name: "group-left", routeID: "polder-classic", event: group, eventSessionID: "stand-in", seconds: 900,
                      script: [[0, 180], [120, 90], [500, 200]], actions: [(200, "bottle"), (400, "leave")]),
      SimRideScenario(name: "too-short", routeID: "harbour-crit", seconds: 50, every: 10, script: [[0, 200]]),
    ]
  }

  @Test func rides() throws {
    let cases = Self.scenarios.map { Golden.Case($0.name, input: $0.input(), output: $0.run()) }
    try SimGolden.check("ride-sessions", cases)
  }
}
