import Foundation
import Testing
@testable import ZephyrKit

/// The power model, drafting and pace partners: the Rust `physics`, `drafting` and `partner` modules' parity.
struct SimPhysicsGoldenTests {
  init() { TestCatalog.load() }

  @Test func physics() throws {
    var cases: [Golden.Case] = []
    var random = Golden.Seeded(state: 11)
    var grid: [[String: AnyEncodable]] = []
    for _ in 0..<160 {
      var physics = RidePhysics(riderKg: Double(random.int(48...105)))
      let surface = random.pick(RoadSurface.allCases)
      physics.roll(on: surface)
      let grade = (random.unit() - 0.4) * 0.3, speed = random.unit() * 22, draft = random.unit() * 0.6
      let power = random.unit() * 900
      grid.append(goldenObject([
        "kg": physics.riderKg, "surface": SimJSON.surface(surface), "grade": grade, "speed": speed, "draft": draft, "power": power,
        "resistance": physics.resistance(speed: speed, grade: grade, draft: draft),
        "steadySpeed": physics.steadySpeed(power: power, grade: grade, draft: draft),
        "steadyPower": physics.steadyPower(speed: speed, grade: grade, draft: draft),
        "draftSaving": physics.draftSaving(speed: speed, draft: draft),
        "advance": physics.advance(speed: speed, power: power, grade: grade, draft: draft, dt: 0.05),
      ]))
    }
    cases.append(Golden.Case("grid", input: "seed 11", output: grid))
    // A rider on a real road: power changes every few seconds, the surface sets the roll, 20 ticks a second.
    for id in ["polder-classic", "col-du-vent"] {
      let route = SimRouteGoldenTests.route(id)
      var r = Golden.Seeded(state: 5), speed = 0.0, distance = 0.0, power = 200.0
      var trace: [[Double]] = []
      for tick in 0..<(20 * 900) {
        if tick % 100 == 0 { power = Double(r.int(0...520)) }
        var physics = RidePhysics(riderKg: 72)
        physics.roll(on: route.surface(at: distance))
        speed = physics.advance(speed: speed, power: power, grade: route.smoothedGrade(at: distance), draft: 0, dt: 0.05)
        distance += speed * 0.05
        if tick % 20 == 19 { trace.append([power, speed, distance]) }
      }
      cases.append(Golden.Case("ride-\(id)", input: goldenObject(["route": id, "seed": 5]), output: trace))
    }
    let estimates = SimRouteGoldenTests.routeIDs.map { id in
      let route = SimRouteGoldenTests.route(id), physics = RidePhysics(riderKg: 75)
      return goldenObject(["route": id, "lap": physics.estimatedSeconds(for: route, power: 236),
                           "part": physics.estimatedSeconds(for: route, power: 180, to: route.lengthM * 0.37)])
    }
    cases.append(Golden.Case("estimates", input: "75 kg at 236 W, 180 W to 37%", output: estimates))
    try SimGolden.check("physics", cases)
  }

  @Test func drafting() throws {
    var random = Golden.Seeded(state: 21)
    let packs = (0..<60).map { _ in
      let spots = (0..<random.int(1...9)).map { _ in PackSpot(distance: random.unit() * 16 - 8, lane: 1.2 + random.unit() * 3) }
      let me = PackSpot(distance: 0, lane: 1.2 + random.unit() * 3)
      return goldenObject(["me": [me.distance, me.lane], "others": spots.map { [$0.distance, $0.lane] },
                           "saving": Drafting.saving(at: me, among: spots)])
    }
    try SimGolden.check("drafting", [Golden.Case("packs", input: "seed 21", output: packs)])
  }

  @Test func partners() throws {
    var cases = [Golden.Case("zones", input: [250.0, 72.0], output: PacePartner.partners(ftp: 250, kg: 72).map {
      goldenObject(["name": $0.name, "wattsPerKg": $0.wattsPerKg, "pace": $0.pace.rawValue])
    })]
    cases.append(Golden.Case("shape", input: "grades", output: stride(from: -0.2, through: 0.2, by: 0.0125).map {
      [$0, PacePartner.shape(grade: $0)]
    }))
    let workouts = WorkoutLibrary.all.filter { [.recovery, .endurance, .tempo].contains($0.category) }.prefix(12).map { t in
      let partner = PacePartner.forWorkout(t, ftp: 265, kg: 70)
      let category = t.category == .recovery ? "recovery" : t.category == .endurance ? "endurance" : "other"
      var o = goldenObject(["id": t.id, "category": category, "steps": t.steps(for: .indoor)])
      if let partner { o["partner"] = AnyEncodable(goldenObject(["name": partner.name, "wattsPerKg": partner.wattsPerKg, "pace": partner.pace.rawValue])) }
      return o
    }
    cases.append(Golden.Case("workouts", input: "265 W, 70 kg", output: Array(workouts)))
    try SimGolden.check("partners", cases)
  }
}
