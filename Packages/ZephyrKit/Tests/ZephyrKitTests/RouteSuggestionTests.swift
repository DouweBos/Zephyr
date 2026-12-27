import Foundation
import Testing
@testable import ZephyrKit

struct RouteSuggestionTests {
  init() { TestCatalog.load() }

  private let physics = RidePhysics(riderKg: 75)

  @Test func easyRidesGetFlatRoutes() throws {
    let recovery = try #require(WorkoutLibrary.templates(in: .recovery).first)
    let endurance = try #require(WorkoutLibrary.templates(in: .endurance).first { $0.durationMinutes() <= 90 })
    for template in [recovery, endurance] {
      #expect(!RouteWorkout.wantsClimbs(template))
      let suggestions = RouteWorkout.suggestions(for: template, ftp: 250, physics: physics)
      #expect(suggestions.count == 3)
      let top = try #require(suggestions.first)
      guard case .flat(let gain) = top.fit else { Issue.record("expected a flat fit"); continue }
      // Flatter than the island's average route, and never an alpine pass or a classic climb.
      let average = RouteLibrary.all.map { $0.gainM / ($0.lengthM / 1000) }.reduce(0, +) / Double(RouteLibrary.all.count)
      #expect(gain < average / 2)
      #expect(suggestions.allSatisfy { $0.route.style != .alpine && $0.route.style != .classic })
    }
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
