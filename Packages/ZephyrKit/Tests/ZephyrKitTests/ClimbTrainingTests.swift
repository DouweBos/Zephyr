import Foundation
import Testing
@testable import ZephyrKit

struct ClimbTrainingTests {
  init() { TestCatalog.load() }

  private let physics = RidePhysics(riderKg: 75)
  private let alpine = ["ventoux-bedoin", "alpe-dhuez", "stelvio-prato"]

  @Test func steadyStretchesHoldTheirGrade() throws {
    for id in alpine {
      let route = try #require(RouteLibrary.route(id: id))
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
    #expect(try #require(RouteLibrary.route(id: "koppenberg")).steadySections.isEmpty)
  }

  @Test func thresholdAndSweetSpotIntervalsSitOnTheClimbsSteadyStretches() throws {
    let sessions = [try #require(WorkoutLibrary.templates(in: .threshold).first),
                    try #require(WorkoutLibrary.templates(in: .sweetSpot).first)]
    for template in sessions {
      for id in alpine {
        let route = try #require(RouteLibrary.route(id: id))
        let matched = try #require(RouteWorkout.best(for: template, ftp: 250, physics: physics, routes: [route]))
        let naive = RouteWorkout(steps: template.steps(for: .indoor), ftp: 250, physics: physics, route: route, startM: 0)
        #expect(matched.hardOnClimbs > 0.95, "\(template.id) on \(id)")
        #expect(matched.hardOnSteady > 0.5, "\(template.id) on \(id)")
        #expect(matched.hardOnSteady >= naive.hardOnSteady)
      }
    }
  }

  @Test func aSteadierStartWinsATieOnTheClimb() throws {
    let route = try #require(RouteLibrary.route(id: "alpe-dhuez"))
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
}
