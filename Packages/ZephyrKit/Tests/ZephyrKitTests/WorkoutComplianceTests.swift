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

  @Test func theScoreWeighsEachIntervalsMissByItsLengthAndSurvivesStorage() throws {
    let on = WorkoutCompliance.Interval(index: 1, seconds: 600, averageWatts: 250, targetWatts: 250, allOut: false)
    let under = WorkoutCompliance.Interval(index: 3, seconds: 300, averageWatts: 225, targetWatts: 250, allOut: false)
    let over = WorkoutCompliance.Interval(index: 5, seconds: 300, averageWatts: 275, targetWatts: 250, allOut: false)
    let sprint = WorkoutCompliance.Interval(index: 7, seconds: 30, averageWatts: 700, targetWatts: 600, allOut: true)
    #expect(on.score == 1 && abs(under.score - 0.9) < 1e-9 && abs(over.score - 250.0 / 275) < 1e-9 && sprint.score == 1)
    let compliance = WorkoutCompliance(intervals: [on, under], loadRatio: 0.95, plannedTSS: 80, actualTSS: 76,
                                       timeInZone: [2: 600, 4: 900])
    #expect(abs((compliance.score ?? 0) - (600 + 0.9 * 300) / 900) < 1e-9)
    #expect(WorkoutCompliance(intervals: [], loadRatio: nil).score == nil)
    let back = try JSONDecoder().decode(WorkoutCompliance.self, from: JSONEncoder().encode(compliance))
    #expect(back == compliance)
  }

  @Test func timeInZonesCountsEachSecondOnce() {
    let zones = TrainingSummary.timeInZones(power: [0, 100, 100, 250, 400], ftp: 250)
    #expect(zones.values.reduce(0, +) == 4)
    #expect(zones[1] == 2 && zones[4] == 1)
  }
}
