import Foundation
import Testing
@testable import ZephyrKit

struct ClimbTrainingTests {
  init() {
    TestCatalog.load()
    TestRoutes.install()
  }

  private let physics = RidePhysics(riderKg: 75)
  private let alpine = ["ventoux-bedoin", "alpe-dhuez", "stelvio-prato"]

  @Test func steadyStretchesHoldTheirGrade() throws {
    for id in alpine {
      let route = try #require(TestRoutes.route(id: id))
      #expect(!route.steadySections.isEmpty, "\(id)")
      let centred = Route.smooth(route.points.map(\.grade), radius: 10)
      for steady in route.steadySections {
        #expect(steady.lengthM >= Route.steadyMinM)
        #expect(route.climbs.contains { steady.startM >= $0.startM && steady.endM <= $0.endM + Route.spacing })
        let grades = centred[Int(steady.startM / Route.spacing)...Int(steady.endM / Route.spacing)]
        #expect((grades.max() ?? 1) - (grades.min() ?? 0) <= Route.steadyBand + 1e-9, "\(id) at \(steady.startM)")
        #expect(grades.allSatisfy { $0 >= RouteWorkout.climbGrade })
      }
    }
    // The Koppenberg is a wall, too short to hold a power on.
    #expect(try #require(TestRoutes.route(id: "koppenberg")).steadySections.isEmpty)
  }

  @Test func thresholdAndSweetSpotIntervalsSitOnTheClimbsSteadyStretches() throws {
    let sessions = [try #require(WorkoutLibrary.templates(in: .threshold).first),
                    try #require(WorkoutLibrary.templates(in: .sweetSpot).first)]
    for template in sessions {
      for id in alpine {
        let route = try #require(TestRoutes.route(id: id))
        let matched = try #require(RouteWorkout.best(for: template, ftp: 250, physics: physics, routes: [route]))
        let naive = RouteWorkout(steps: template.steps(for: .indoor), ftp: 250, physics: physics, route: route, startM: 0)
        #expect(matched.hardOnClimbs > 0.95, "\(template.id) on \(id)")
        #expect(matched.hardOnSteady > 0.5, "\(template.id) on \(id)")
        #expect(matched.hardOnSteady >= naive.hardOnSteady)
      }
    }
  }

  @Test func aSteadierStartWinsATieOnTheClimb() throws {
    let route = try #require(TestRoutes.route(id: "alpe-dhuez"))
    let template = try #require(WorkoutLibrary.templates(in: .sweetSpot).first)
    let steps = template.steps(for: .indoor)
    let starts = stride(from: 0, to: route.lengthM, by: 250).map {
      RouteWorkout(steps: steps, ftp: 250, physics: physics, route: route, startM: $0)
    }
    let best = try #require(RouteWorkout.best(for: template, ftp: 250, physics: physics, routes: [route]))
    let tied = starts.filter { abs($0.hardOnClimbs - best.hardOnClimbs) <= 0.01 }
    #expect(tied.count > 1)
    #expect(tied.allSatisfy { $0.hardOnSteady <= best.hardOnSteady + 0.01 })
  }

  @Test func placementsKeepPaceWithTheRideAtClimbingSpeeds() throws {
    // A long warm-up on the Col du Vent's 9–10% is where coarse steps lost the plot: the ride at 20 Hz is the truth.
    let route = try #require(TestRoutes.route(id: "col-du-vent"))
    for id in ["test-ftp20", "test-ramp"] {
      let template = try #require(WorkoutLibrary.template(id: id))
      let steps = template.steps(for: .indoor), start = try #require(route.climbs.first).startM
      let laid = RouteWorkout(steps: steps, ftp: 250, physics: physics, route: route, startM: start)
      var distance = start, speed = 0.0
      for (step, placed) in zip(steps, laid.placements) {
        for tick in 0..<(step.durationSec * 20) {
          let fraction = Double(tick) / 20 / Double(max(1, step.durationSec))
          let target = step.allOut ? 1.5 : step.powerLow + (step.powerHigh - step.powerLow) * fraction
          speed = physics.advance(speed: speed, power: target * 250, grade: route.smoothedGrade(at: distance), dt: 0.05)
          distance += speed * 0.05
        }
        #expect(abs(placed.endM - distance) <= max(60, (distance - start) * 0.03), "\(id): \(Int(placed.endM)) laid, \(Int(distance)) ridden")
      }
    }
  }

  @Test func amongStartsAsGoodTheLeastEasyTimeOnClimbsWins() throws {
    let route = try #require(TestRoutes.route(id: "col-du-vent"))
    let template = try #require(WorkoutLibrary.template(id: "test-ramp"))
    let steps = template.steps(for: .indoor)
    let best = try #require(RouteWorkout.best(for: template, ftp: 250, physics: physics, routes: [route]))
    let tied = stride(from: 0, to: route.lengthM, by: 250).map {
      RouteWorkout(steps: steps, ftp: 250, physics: physics, route: route, startM: $0)
    }.filter { abs($0.hardOnClimbs - best.hardOnClimbs) <= 0.01 && abs($0.hardOnSteady - best.hardOnSteady) <= 0.01 }
    #expect(tied.allSatisfy { $0.easyOnClimbs >= best.easyOnClimbs - 0.01 })
  }
}
