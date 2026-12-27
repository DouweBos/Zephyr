import Foundation
import Testing
@testable import ZephyrKit

struct TestRideTests {
  init() { TestCatalog.load() }

  @Test func allOutStepsReleaseTheTrainer() throws {
    let template = try #require(WorkoutLibrary.template(id: "test-ftp20"))
    var player = WorkoutPlayer(template: template, ftp: 250)
    #expect(player.targetWatts != nil)
    while player.current?.allOut != true { player.skipInterval() }
    #expect(player.targetWatts == nil && player.ergWatts == nil)
    #expect(player.current?.durationSec == 1200)
    player.skipInterval()
    #expect(player.current?.kind == .cooldown && player.targetWatts != nil)
  }

  @Test func rampEndsWhenTheRiderCracks() throws {
    let template = try #require(WorkoutLibrary.template(id: "test-ramp"))
    var player = WorkoutPlayer(template: template, ftp: 250)
    #expect(player.endsOnFailure)
    while player.current?.kind != .interval { player.skipInterval() }
    for _ in 0..<30 {
      player.observe(power: Double(player.targetWatts ?? 0), cadence: 90)
      player.advance()
    }
    #expect(!player.endedOnFailure)
    for _ in 0..<15 {
      player.observe(power: 100, cadence: 85)
      player.advance()
    }
    #expect(player.endedOnFailure)
    #expect(player.current?.kind == .cooldown)
  }

  @Test func ordinaryWorkoutsNeverEndOnFailure() throws {
    var player = WorkoutPlayer(template: try #require(WorkoutLibrary.template(id: "vo2-5x4")), ftp: 250)
    player.skipInterval()
    for _ in 0..<30 { player.observe(power: 0, cadence: 0); player.advance() }
    #expect(!player.endedOnFailure)
  }
}
