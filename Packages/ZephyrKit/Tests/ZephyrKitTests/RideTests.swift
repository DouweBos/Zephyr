import Foundation
import Testing
@testable import ZephyrKit

struct RideTests {
  init() { TestCatalog.load() }

  private let physics = RidePhysics(riderKg: 75)

  @Test func flatSpeedMatchesThePowerModel() {
    let kph = physics.steadySpeed(power: 250, grade: 0) * 3.6
    #expect(kph > 36 && kph < 38.5)
    // Climbing is gravity-bound: 250 W up 8% is about 11 km/h.
    let climbing = physics.steadySpeed(power: 250, grade: 0.08) * 3.6
    #expect(climbing > 10 && climbing < 13)
    // Coasting down 6% still rolls fast.
    #expect(physics.steadySpeed(power: 0, grade: -0.06) * 3.6 > 40)
  }

  @Test func aHeavierRiderClimbsSlowerAtTheSamePower() {
    // The rider's profile weight goes into gravity's pull: 250 W up 8% at 60 kg against 90 kg.
    let light = RidePhysics(riderKg: 60), heavy = RidePhysics(riderKg: 90)
    let up = (light.steadySpeed(power: 250, grade: 0.08), heavy.steadySpeed(power: 250, grade: 0.08))
    #expect(up.1 < up.0 * 0.8)
    // On the flat the extra weight barely matters: air drag dominates.
    let flat = (light.steadySpeed(power: 250, grade: 0), heavy.steadySpeed(power: 250, grade: 0))
    #expect(flat.1 > flat.0 * 0.97)
    // At the same watts per kilo they climb at much the same speed.
    #expect(abs(RidePhysics(riderKg: 90).steadySpeed(power: 375, grade: 0.08) - up.0) < 0.35)
  }

  @Test func speedBuildsTowardsTheSteadyState() {
    var speed = 0.0
    for _ in 0..<600 { speed = physics.advance(speed: speed, power: 250, grade: 0, dt: 0.1) }
    let early = speed
    for _ in 0..<3000 { speed = physics.advance(speed: speed, power: 250, grade: 0, dt: 0.1) }
    #expect(early < speed)
    #expect(abs(speed - physics.steadySpeed(power: 250, grade: 0)) < 0.2)
  }

  @Test func gradeIsSmoothedOverTheRoadAhead() throws {
    let route = try #require(RouteLibrary.route(id: "col-du-vent"))
    let steps = stride(from: 0, to: route.lengthM - 100, by: 10).map { route.smoothedGrade(at: $0) }
    let jumps = zip(steps, steps.dropFirst()).map { abs($1 - $0) }
    // Within a road grade changes slowly; the sharpest change is a crest at a junction, still under 2.5% per 10 m.
    #expect((jumps.sorted().dropLast(jumps.count / 100).last ?? 1) < 0.006)
    #expect((jumps.max() ?? 1) < 0.025)
  }

  @Test func hardIntervalsLandOnClimbs() throws {
    let threshold = try #require(WorkoutLibrary.templates(in: .threshold).first { $0.durationMinutes() <= 75 })
    let hills = RouteLibrary.all.filter { $0.style == .hills }
    let matched = try #require(RouteWorkout.best(for: threshold, ftp: 250, physics: physics, routes: hills))
    let naive = RouteWorkout(steps: threshold.steps(for: .indoor), ftp: 250, physics: physics, route: hills[0], startM: 0)
    #expect(matched.hardOnClimbs > 0.5)
    #expect(matched.hardOnClimbs >= naive.hardOnClimbs)
  }

  @Test func routeTimeFollowsPowerAndClimbing() throws {
    let flat = try #require(RouteLibrary.route(id: "polder-loop"))
    let hours = physics.estimatedSeconds(for: flat, power: 200) / 3600
    #expect(abs(flat.lengthM / 1000 / hours - physics.steadySpeed(power: 200, grade: 0) * 3.6) < 3)
    #expect(physics.estimatedSeconds(for: flat, power: 250) < physics.estimatedSeconds(for: flat, power: 200))
  }

  @Test func simulationCommandEncodesFTMS() {
    let data = FTMS.Command.simulation(windSpeed: 0, grade: 0.05, crr: 0.004, windResistance: 0.51).data
    #expect([UInt8](data) == [0x11, 0, 0, 0xF4, 0x01, 40, 51])
    let down = FTMS.Command.simulation(windSpeed: 0, grade: -0.02, crr: 0.004, windResistance: 0.51).data
    #expect([UInt8](down)[3...4] == [0x38, 0xFF])
  }
}
