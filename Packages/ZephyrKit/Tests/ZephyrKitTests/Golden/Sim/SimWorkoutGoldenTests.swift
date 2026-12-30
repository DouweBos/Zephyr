import Foundation
import Testing
@testable import ZephyrKit

/// The workout player, its compliance tracker and the recorder as a ride drives them each second: the Rust
/// `workout` module's parity (crates/sim/src/workout/).
struct SimWorkoutGoldenTests {
  init() { TestCatalog.load() }

  /// Workouts covering every kind of step the player treats differently.
  static func templates() -> [WorkoutTemplate] {
    let all = WorkoutLibrary.all
    let picks: [(WorkoutTemplate) -> Bool] = [
      { $0.steps.contains(where: \.allOut) },
      { $0.steps.contains(where: \.maxSustainable) },
      { $0.steps.contains(where: \.freeRide) },
      { $0.test?.endsOnFailure == true },
      { $0.steps.contains { $0.cadence != nil } },
      { $0.steps.contains { !$0.cues.isEmpty } },
      { $0.steps.contains { $0.kind == .ramp } },
      { $0.category == .endurance },
    ]
    var out: [WorkoutTemplate] = []
    for pick in picks {
      if let t = all.first(where: pick), !out.contains(where: { $0.id == t.id }) { out.append(t) }
    }
    return out + [synthetic]
  }

  /// Steps the catalog may not have: free ride, maximal sustainable, cadence, cues, a mid-workout ramp.
  static let synthetic = WorkoutTemplate(id: "synthetic", name: "Synthetic", category: .torque, summary: "", steps: [
    WorkoutStep(kind: .warmup, durationSec: 300, powerLow: 0.45, powerHigh: 0.7),
    WorkoutStep(kind: .interval, durationSec: 240, powerLow: 0.85, cadence: 60,
                cues: [WorkoutCue(text: "Big gear"), WorkoutCue(offsetSec: 30, text: "Stay seated"), WorkoutCue(offsetSec: 35, text: "Overlap")]),
    WorkoutStep(kind: .recovery, durationSec: 120, powerLow: 0.5),
    WorkoutStep(kind: .interval, durationSec: 25, powerLow: 1.2),
    WorkoutStep(kind: .ramp, durationSec: 360, powerLow: 0.7, powerHigh: 1.05),
    WorkoutStep(kind: .steady, durationSec: 300, powerLow: 0.75, freeRide: true),
    WorkoutStep(kind: .interval, durationSec: 480, powerLow: 1.0, maxSustainable: true, cues: [WorkoutCue(offsetSec: 60, text: "Settle")]),
    WorkoutStep(kind: .recovery, durationSec: 180, powerLow: 0.5, cadence: 95),
    WorkoutStep(kind: .interval, durationSec: 20, powerLow: 1.8, allOut: true),
    WorkoutStep(kind: .cooldown, durationSec: 300, powerLow: 0.6, powerHigh: 0.4),
  ])

  /// Each second's power, cadence and the rider's taps, from a seed.
  struct Second: Encodable {
    let power: Double?
    let cadence: Double?
    let actions: [String]
  }

  static func script(seconds: Int, seed: UInt64) -> [Second] {
    var random = Golden.Seeded(state: seed)
    var dip = 0
    return (0..<seconds).map { k in
      var actions: [String] = []
      if k % 173 == 50 { actions.append("skip") }
      if k % 311 == 100 { actions.append("extend") }
      if k % 97 == 20 { actions.append("up") }
      if k % 131 == 60 { actions.append("down") }
      if k == 400 || k == 430 { actions.append("pause") }
      if k % 257 == 200 || k % 257 == 240 { actions.append("erg") }
      if random.chance(0.02) { dip = 6 }
      let cadence: Double? = random.chance(0.03) ? nil : dip > 0 ? 30 + random.unit() * 20 : 80 + random.unit() * 20
      dip = max(0, dip - 1)
      let power: Double? = random.chance(0.02) ? nil : (40 + random.unit() * 360).rounded()
      return Second(power: power, cadence: cadence, actions: actions)
    }
  }

  @Test func players() throws {
    let ftp = 250.0
    var cases: [Golden.Case] = []
    for (n, template) in Self.templates().enumerated() {
      var player = WorkoutPlayer(template: template, ftp: ftp, variant: .indoor)
      var tracker = ComplianceTracker()
      let script = Self.script(seconds: min(player.totalSec + 60, 2400), seed: UInt64(300 + n))
      var rows: [[AnyEncodable]] = []
      for second in script {
        let (power, cadence) = (second.power, second.cadence)
        for action in second.actions {
          switch action {
          case "skip": player.skipInterval()
          case "extend": player.extendInterval()
          case "up": player.adjustIntensity(by: 0.05)
          case "down": player.adjustIntensity(by: -0.05)
          case "pause": player.togglePause()
          default: player.toggleErg()
          }
        }
        tracker.record(power: power, interval: player.current, target: player.askedWatts)
        player.observe(power: power, cadence: cadence)
        player.advance()
        rows.append([
          AnyEncodable(player.position), AnyEncodable(player.elapsed), AnyEncodable(player.currentIndex ?? -1),
          AnyEncodable(player.targetWatts), AnyEncodable(player.ergWatts), AnyEncodable(player.guideWatts),
          AnyEncodable(player.askedWatts), AnyEncodable(String(describing: player.ergStatus)), AnyEncodable(player.cue),
          AnyEncodable(player.timeLeftInInterval), AnyEncodable(player.timeLeft), AnyEncodable(player.nextTargetWatts),
          AnyEncodable(player.isFinished), AnyEncodable(player.resumeCadence), AnyEncodable(player.pausesPowerMatch),
          AnyEncodable(player.isErgEased), AnyEncodable(player.endedOnFailure), AnyEncodable(player.intensity),
        ])
      }
      let compliance = tracker.compliance(actualTSS: 61.5, plannedTSS: 70)
      cases.append(Golden.Case(template.id, input: goldenObject([
        "steps": template.steps(for: .indoor), "ftp": ftp, "endsOnFailure": template.test?.endsOnFailure ?? false,
        "script": script,
      ]), output: goldenObject([
        "rows": rows,
        "intervals": player.intervals.map { [$0.startSec, $0.durationSec] },
        "averages": player.intervals.map { tracker.averageWatts(in: $0.index) },
        "compliance": goldenObject([
          "intervals": compliance.intervals.map {
            [AnyEncodable($0.index), AnyEncodable($0.seconds), AnyEncodable($0.averageWatts), AnyEncodable($0.targetWatts),
             AnyEncodable($0.allOut), AnyEncodable($0.isHit), AnyEncodable($0.score)]
          },
          "score": compliance.score, "hit": compliance.hit, "loadRatio": compliance.loadRatio,
          "isLoadAsPlanned": compliance.isLoadAsPlanned,
        ]),
      ])))
    }
    try SimGolden.check("workout-players", cases)
  }
}
