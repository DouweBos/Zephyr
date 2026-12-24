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

  @Test func speedBuildsTowardsTheSteadyState() {
    var speed = 0.0
    for _ in 0..<600 { speed = physics.advance(speed: speed, power: 250, grade: 0, dt: 0.1) }
    let early = speed
    for _ in 0..<3000 { speed = physics.advance(speed: speed, power: 250, grade: 0, dt: 0.1) }
    #expect(early < speed)
    #expect(abs(speed - physics.steadySpeed(power: 250, grade: 0)) < 0.2)
  }

  @Test func aSeedMakesTheSameClosedRouteEveryTime() throws {
    let a = Route(id: "a", name: "A", style: .hills, lengthKm: 30, seed: 7)
    let b = Route(id: "a", name: "A", style: .hills, lengthKm: 30, seed: 7)
    #expect(a.points == b.points)
    let first = try #require(a.points.first), last = try #require(a.points.last)
    // The loop closes: the end is one spacing from the start, and the height comes back.
    #expect(hypot(last.x - first.x, last.y - first.y) < Route.spacing * 3)
    #expect(abs(a.elevation(at: a.lengthM - 1) - first.elevationM) < 10)
    #expect(Route(id: "c", name: "C", style: .hills, lengthKm: 30, seed: 8).points != a.points)
  }

  @Test func stylesClimbAsTheirNamesSay() {
    let gain = { (style: RouteStyle) in
      (1...4).map { Route(id: "", name: "", style: style, lengthKm: 50, seed: UInt64($0)).gainM / 50 }.reduce(0, +) / 4
    }
    #expect(gain(.flats) < gain(.coast))
    #expect(gain(.coast) < gain(.alpine))
    #expect(RouteLibrary.all.filter { $0.style == .alpine }.allSatisfy { route in route.climbs.contains { $0.lengthM >= 3000 } })
  }

  @Test func gradeIsSmoothedOverTheRoadAhead() {
    let route = Route(id: "", name: "", style: .alpine, lengthKm: 30, seed: 3)
    let steps = stride(from: 0, to: route.lengthM - 100, by: 10).map { route.smoothedGrade(at: $0) }
    let jumps = zip(steps, steps.dropFirst()).map { abs($1 - $0) }
    #expect((jumps.max() ?? 1) < 0.01)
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
    let flat = try #require(RouteLibrary.route(id: "polder-lap"))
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
