import Foundation
import Testing
@testable import ZephyrKit

struct WorkoutComplianceTests {
  init() { TestCatalog.load() }

  /// Rides the whole workout at `share` of each target, `fade` lower on the last interval.
  private func ride(_ id: String, share: Double, fadeLast: Double = 1) throws -> (ComplianceTracker, WorkoutPlayer) {
    var player = WorkoutPlayer(template: try #require(WorkoutLibrary.template(id: id)), ftp: 250)
    var tracker = ComplianceTracker()
    let lastWork = player.intervals.last { $0.kind == .interval }?.index
    while !player.isFinished {
      let asked = player.askedWatts ?? 0
      let fade = player.currentIndex == lastWork ? fadeLast : 1
      tracker.record(power: asked * share * fade, interval: player.current, target: player.askedWatts)
      player.advance()
    }
    return (tracker, player)
  }

  @Test func intervalsRiddenOnTargetAreHit() throws {
    let (tracker, player) = try ride("vo2-5x4", share: 1.02)
    let compliance = tracker.compliance(actualTSS: 80, plannedTSS: 78)
    let work = player.intervals.filter { $0.kind == .interval }.count
    #expect(compliance.intervals.count == work)
    #expect(compliance.hit == work)
    #expect(compliance.isLoadAsPlanned)
  }

  @Test func aFadedIntervalAndALightLoadShow() throws {
    let (tracker, _) = try ride("vo2-5x4", share: 1, fadeLast: 0.8)
    let compliance = tracker.compliance(actualTSS: 50, plannedTSS: 78)
    #expect(compliance.hit == compliance.intervals.count - 1)
    #expect(compliance.intervals.last?.isHit == false)
    #expect(!compliance.isLoadAsPlanned)
  }

  @Test func warmUpsRecoveriesAndSkippedStubsDontCount() throws {
    var player = WorkoutPlayer(template: try #require(WorkoutLibrary.template(id: "vo2-5x4")), ftp: 250)
    var tracker = ComplianceTracker()
    for _ in 0..<20 { tracker.record(power: 50, interval: player.current, target: player.askedWatts); player.advance() }
    player.skipInterval()
    for _ in 0..<10 { tracker.record(power: 300, interval: player.current, target: player.askedWatts); player.advance() }
    #expect(tracker.compliance(actualTSS: nil, plannedTSS: nil).intervals.isEmpty)
    #expect(tracker.averageWatts(in: try #require(player.currentIndex)) == 300)
  }

  @Test func allOutStepsCountAgainstTheirExpectedEffort() throws {
    var player = WorkoutPlayer(template: try #require(WorkoutLibrary.template(id: "test-ftp20")), ftp: 250)
    while player.current?.allOut != true { player.skipInterval() }
    var tracker = ComplianceTracker()
    let expected = try #require(player.askedWatts)
    for _ in 0..<60 { tracker.record(power: expected * 1.2, interval: player.current, target: player.askedWatts); player.advance() }
    let interval = try #require(tracker.compliance(actualTSS: nil, plannedTSS: nil).intervals.first)
    #expect(interval.allOut && interval.isHit)
  }
}
