import Foundation
import Testing
@testable import ZephyrKit

struct RouteSuggestionTests {
  init() {
    TestCatalog.load()
    TestRoutes.install()
  }

  private let physics = RidePhysics(riderKg: 75)

  @Test func easyRidesGetFlatRoutes() throws {
    let recovery = try #require(WorkoutLibrary.templates(in: .recovery).first)
    let endurance = try #require(WorkoutLibrary.templates(in: .endurance).first { $0.durationMinutes() <= 90 })
    for template in [recovery, endurance] {
      #expect(!RouteWorkout.wantsClimbs(template))
      let suggestions = RouteWorkout.suggestions(for: template, ftp: 250, physics: physics)
      #expect(!suggestions.isEmpty)
      let top = try #require(suggestions.first)
      guard case .flat(let gain) = top.fit else { Issue.record("expected a flat fit"); continue }
      // Flatter than the island's average route, and never an alpine pass or a classic climb.
      let average = TestRoutes.all.map { $0.gainM / ($0.lengthM / 1000) }.reduce(0, +) / Double(TestRoutes.all.count)
      #expect(gain < average / 2)
      #expect(suggestions.allSatisfy { $0.route.style != .alpine && $0.route.style != .classic })
      #expect(suggestions.allSatisfy { !RouteWorkout.hasWall($0.route) })
      #expect(!suggestions.contains { $0.route.id == "mills-and-marsh" }, "the Cobbler's Wall is a cobbled climb")
    }
  }

  @Test func sprintSessionsPutTheirSprintsOnSprintSegments() throws {
    for id in ["tempo-sprint-6x3", "tempo-sprint-4x5"] {
      let template = try #require(WorkoutLibrary.template(id: id))
      #expect(!RouteWorkout.wantsClimbs(template))
      let top = try #require(RouteWorkout.suggestions(for: template, ftp: 250, physics: physics).first)
      guard case .sprints(let landed, let of, _) = top.fit else { Issue.record("expected a sprint fit for \(id)"); continue }
      #expect(landed >= 1 && of >= landed)
      #expect(top.workout.sprintsOnSegments == landed)
    }
  }

  @Test func cobbledOrSteepClimbsAreWalls() throws {
    let mills = try #require(TestRoutes.route(id: "polder-classic"))
    #expect(RouteWorkout.hasWall(mills), "the Cobbler's Wall, cobbled at 6%")
    let polder = try #require(TestRoutes.route(id: "polder-loop"))
    #expect(!RouteWorkout.hasWall(polder))
    // Picked by hand, a route with a wall still carries an easy workout.
    let recovery = try #require(WorkoutLibrary.templates(in: .recovery).first)
    #expect(RouteWorkout.suggestions(for: recovery, ftp: 250, physics: physics, routes: [mills]).count == 1)
  }

  @Test func hardWorkoutsGetClimbsUnderTheirIntervals() throws {
    for category in [WorkoutCategory.threshold, .vo2max] {
      let template = try #require(WorkoutLibrary.templates(in: category).first { $0.durationMinutes() <= 75 })
      #expect(RouteWorkout.wantsClimbs(template))
      let suggestions = RouteWorkout.suggestions(for: template, ftp: 250, physics: physics)
      let top = try #require(suggestions.first)
      guard case .climbs(let share) = top.fit else { Issue.record("expected a climbing fit"); continue }
      #expect(share > 0.5)
      #expect(top.route.style != .flats)
      // Best first, and different routes.
      let shares = suggestions.compactMap { if case .climbs(let s) = $0.fit { s } else { nil } }
      #expect(shares == shares.sorted(by: >))
      #expect(Set(suggestions.map(\.id)).count == suggestions.count)
    }
  }
}
