import Foundation
import Testing
@testable import ZephyrKit

/// What the trainer is told each second of a scripted ride: ERG, SIM, draft, road feel, handovers and the release.
/// The Rust `workout::TrainerDirector` and `TrainerHandover`'s parity.
struct SimDirectorGoldenTests {
  init() { TestCatalog.load() }

  struct Second: Encodable {
    let grade: Double
    let surface: String
    let draft: Double
    let speed: Double
    let gear: Int
    let cadence: Double?
    let paused: Bool
    let actions: [String]
    let handover: Double?
    let forget: Bool
  }

  struct Scenario {
    let name: String
    let feel: TrainerFeel
    let template: WorkoutTemplate?
    let world: Bool
    let seed: UInt64
  }

  static func script(_ seed: UInt64, seconds: Int) -> [Second] {
    var random = Golden.Seeded(state: seed)
    var grade = 0.0, gear = 12, paused = false
    let surfaces = RoadSurface.allCases
    var surface = RoadSurface.asphalt
    return (0..<seconds).map { k in
      grade = min(0.15, max(-0.12, grade + (random.unit() - 0.5) * 0.01))
      if random.chance(0.03) { surface = random.pick(surfaces) }
      if random.chance(0.05) { gear = min(24, max(1, gear + (random.chance(0.5) ? 1 : -1))) }
      if k % 211 == 150 { paused.toggle() }
      if k % 211 == 170 { paused.toggle() }
      var actions: [String] = []
      if k % 157 == 30 { actions.append("erg") }
      if k % 263 == 90 { actions.append("skip") }
      if k % 89 == 10 { actions.append(random.chance(0.5) ? "up" : "down") }
      let handover: Double? = k % 157 == 30 || k % 301 == 5 ? (random.unit() * 300).rounded() : nil
      return Second(grade: grade, surface: String(describing: surface), draft: random.chance(0.3) ? 0 : random.unit() * 0.6,
                    speed: random.unit() * 14, gear: gear, cadence: random.chance(0.1) ? nil : 50 + random.unit() * 60,
                    paused: paused, actions: actions, handover: handover, forget: k % 401 == 399)
    }
  }

  static func command(_ c: TrainerCommand) -> [AnyEncodable] {
    switch c {
    case .targetPower(let w): [AnyEncodable("target"), AnyEncodable(w)]
    case .simulation(let g, let crr): [AnyEncodable("sim"), AnyEncodable(g), AnyEncodable(crr)]
    case .draft(let d): [AnyEncodable("draft"), AnyEncodable(d)]
    case .roadFeel(let f): [AnyEncodable("feel"), AnyEncodable(String(describing: f.surface)), AnyEncodable(f.intensity)]
    }
  }

  @Test func rides() throws {
    let interval = WorkoutLibrary.all.first { $0.category == .vo2max }!
    let scenarios = [
      Scenario(name: "erg-workout", feel: .standard, template: interval, world: true, seed: 501),
      Scenario(name: "synthetic-shifting", feel: TrainerFeel(virtualShifting: true, roadFeelStrength: 1.5),
               template: SimWorkoutGoldenTests.synthetic, world: true, seed: 502),
      Scenario(name: "free-ride-full-grade", feel: TrainerFeel(difficulty: 1, descentShare: 1, roadFeel: false), template: nil,
               world: true, seed: 503),
      Scenario(name: "flat-no-world", feel: .standard, template: interval, world: false, seed: 504),
    ]
    let cases = scenarios.map { s in
      let script = Self.script(s.seed, seconds: 1300)
      var player = s.template.map { WorkoutPlayer(template: $0, ftp: 260, variant: .indoor) }
      var director = TrainerDirector()
      var handover: TrainerHandover?
      var rows: [[[AnyEncodable]]] = []
      for second in script {
        for action in second.actions {
          switch action {
          case "erg": player?.toggleErg()
          case "skip": player?.skipInterval()
          case "up": player?.adjustIntensity(by: 0.05)
          default: player?.adjustIntensity(by: -0.05)
          }
        }
        if second.paused != (player?.isPaused ?? second.paused) { player?.togglePause() }
        player?.advance()
        if let from = second.handover { handover = TrainerHandover(fromWatts: from) }
        if second.forget { director.forget() }
        let surface = RoadSurface.allCases.first { String(describing: $0) == second.surface }!
        let road = s.world ? TrainerDirector.Road(grade: second.grade, crr: surface.crr, draft: second.draft, feel: s.feel,
                                                  gear: second.gear, cadence: second.cadence, massKg: 79) : nil
        let wanted = TrainerDirector.control(player: player, road: road, paused: second.paused)
        let control = handover?.shape(wanted) ?? wanted
        let feel = second.paused ? RoadFeel.off : s.feel.roadFeel(on: surface, speed: second.speed)
        rows.append(director.commands(for: control, feel: feel).map(Self.command))
        handover?.step()
        if handover?.isDone == true { handover = nil }
      }
      rows.append(director.commands(for: .released, feel: .off).map(Self.command))
      return Golden.Case(s.name, input: goldenObject([
        "feel": s.feel, "steps": s.template?.steps(for: .indoor), "ftp": 260.0, "world": s.world, "script": script,
      ]), output: rows)
    }
    try SimGolden.check("director-rides", cases)
  }
}
