import Foundation
import Testing
@testable import ZephyrKit

struct ImportedComplianceTests {
  init() { TestCatalog.load() }

  /// A Strava ride: `before` s riding to the start at 150 W, the workout at `share` of each target (the last interval
  /// at `fadeLast` of it), then 10 min home at 120 W.
  private func ride(_ template: WorkoutTemplate, before: Int, share: Double, fadeLast: Double = 1) -> Activity {
    let intervals = WorkoutPlayer(template: template, ftp: 250).intervals
    let lastWork = intervals.last { $0.kind == .interval }?.index
    var power = [Double](repeating: 150, count: before)
    for interval in intervals {
      let fade = interval.index == lastWork ? fadeLast : 1
      for offset in 0..<interval.durationSec { power.append(interval.target(at: offset) * share * fade) }
    }
    power += [Double](repeating: 120, count: 600)
    return Activity(id: "strava-1", source: .strava, externalId: "1", name: "Morning Ride", sport: .ride, startDate: .now,
                    durationSec: power.count, streams: ActivityStreams(time: Array(power.indices), power: power))
  }

  @Test func anImportedRideIsFoundInsideTheRideAndScoredLikeAZephyrRide() throws {
    let template = try #require(WorkoutLibrary.template(id: "vo2-5x4"))
    let activity = ride(template, before: 903, share: 1.02)
    let power = try #require(activity.streams?.power)
    let targets = WorkoutPlayer(template: template, ftp: 250).intervals.flatMap { i in (0..<i.durationSec).map { i.target(at: $0) as Double? } }
    #expect(ImportedCompliance.bestOffset(power: power, targets: targets) == 903)
    let compliance = try #require(ImportedCompliance.score(activity, template: template, variant: .indoor, ftp: 250,
                                                           plannedTSS: template.tss(for: .indoor)))
    let work = WorkoutPlayer(template: template, ftp: 250).intervals.filter { $0.kind == .interval }.count
    #expect(compliance.intervals.count == work)
    #expect(compliance.hit == work)
    #expect(compliance.isLoadAsPlanned)
    #expect((compliance.score ?? 0) > 0.95)
  }

  @Test func aFadedIntervalShowsAsMissed() throws {
    let template = try #require(WorkoutLibrary.template(id: "vo2-5x4"))
    let compliance = try #require(ImportedCompliance.score(ride(template, before: 300, share: 1, fadeLast: 0.75),
                                                           template: template, variant: .indoor, ftp: 250, plannedTSS: nil))
    #expect(compliance.hit == compliance.intervals.count - 1)
    #expect(compliance.intervals.last?.isHit == false)
  }

  @Test func ridesWithoutPowerTooShortOrAlreadyScoredArent() throws {
    let template = try #require(WorkoutLibrary.template(id: "vo2-5x4"))
    var noPower = ride(template, before: 0, share: 1)
    noPower.streams?.power = nil
    #expect(ImportedCompliance.score(noPower, template: template, variant: .indoor, ftp: 250, plannedTSS: nil) == nil)
    let short = Activity(id: "s", source: .garmin, name: "Short", sport: .ride, startDate: .now, durationSec: 300,
                         streams: ActivityStreams(time: Array(0..<300), power: [Double](repeating: 200, count: 300)))
    #expect(ImportedCompliance.score(short, template: template, variant: .indoor, ftp: 250, plannedTSS: nil) == nil)
    var scored = ride(template, before: 0, share: 1)
    scored.compliance = WorkoutCompliance(intervals: [], loadRatio: nil)
    #expect(ImportedCompliance.score(scored, template: template, variant: .indoor, ftp: 250, plannedTSS: nil) == nil)
  }
}
