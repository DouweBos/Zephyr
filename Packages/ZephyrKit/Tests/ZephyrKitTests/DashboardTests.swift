import Foundation
import Testing
@testable import ZephyrKit

struct DashboardTests {
  init() { TestCatalog.load() }

  let start = Date(timeIntervalSince1970: 1_767_000_000)

  func series(_ daily: [Double]) -> [FitnessPoint] {
    var activities: [Activity] = []
    for (day, tss) in daily.enumerated() where tss > 0 {
      activities.append(Activity(id: "d\(day)", source: .zephyr, name: "Ride", sport: .ride,
                                 startDate: start.addingTimeInterval(Double(day) * 86_400 + 3600), durationSec: 3600, tss: tss))
    }
    return FitnessModel.series(activities: activities, from: start, through: start.addingTimeInterval(Double(daily.count - 1) * 86_400),
                               initialFitness: 50, initialFatigue: 50)
  }

  @Test func readinessIsHighWhenRestedAndLowAfterABigBlock() throws {
    let rested = try #require(Readiness.assess(series(Array(repeating: 50, count: 40) + [0, 0, 0, 0])))
    #expect(rested.level == .ready && rested.score >= 70)
    let cooked = try #require(Readiness.assess(series(Array(repeating: 50, count: 30) + Array(repeating: 140, count: 7) + [0])))
    #expect(cooked.level == .recover)
    #expect(!cooked.factors.contains { $0.title == "Load spike" })
    #expect(cooked.factors.contains { $0.title == "Days in a row" })
  }

  @Test func feelingMovesReadinessMoreThanGoodForm() throws {
    let rested = series(Array(repeating: 50, count: 40) + [0, 0, 0, 0])
    let fine = try #require(Readiness.assess(rested))
    let awful = try #require(Readiness.assess(rested, feeling: .awful))
    let great = try #require(Readiness.assess(rested, feeling: .great))
    #expect(awful.score == fine.score - 25 && awful.level != .ready)
    #expect(great.score > fine.score)
    #expect(awful.factors.contains { $0.title == "Feeling" && $0.detail == "Awful" })
  }

  @Test func checkInsSyncInTheProfileAndExpire() {
    var profile = AthleteProfile()
    let today = start.addingTimeInterval(20 * 86_400)
    profile.checkIn(.tired, on: start)
    profile.checkIn(.good, on: today)
    #expect(profile.feeling(on: today) == .good)
    #expect(profile.feeling(on: start) == nil, "older than two weeks is pruned")
  }

  @Test func fatigueConstantAndThresholdHeartRateAreTheRiders() {
    var profile = AthleteProfile(maxHeartRate: 190)
    #expect(profile.thresholdHeartRate == 171 && profile.fatigueTimeConstant == 7)
    profile.thresholdHeartRateOverride = 165
    profile.fatigueDays = 20
    #expect(profile.thresholdHeartRate == 165 && profile.fatigueTimeConstant == 12)
    #expect(Periodization.rampPoints(fitness: 20) == 4 && Periodization.rampPoints(fitness: 100) == 8)
  }

  @Test func readinessNeedsHistory() {
    #expect(Readiness.assess(series([50, 50, 50])) == nil)
  }

  @Test func trendFollowsFitness() throws {
    #expect(try #require(TrainingSummary.trend(series(Array(repeating: 80, count: 40)))).direction == .improving)
    #expect(try #require(TrainingSummary.trend(series(Array(repeating: 10, count: 40)))).direction == .dropping)
    #expect(try #require(TrainingSummary.trend(series(Array(repeating: 50, count: 40)))).direction == .holding)
  }

  @Test func totalsAndTimeInZones() {
    let streamed = Activity(id: "s", source: .zephyr, name: "Ride", sport: .ride, startDate: start, durationSec: 120,
                            distanceM: 1000, streams: ActivityStreams(time: Array(0..<120), power: Array(repeating: 150, count: 60)
                              + Array(repeating: 300, count: 60)))
    let steady = Activity(id: "n", source: .strava, name: "Ride", sport: .ride, startDate: start.addingTimeInterval(86_400),
                          durationSec: 3600, normalizedPower: 180, tss: 50)
    let totals = TrainingSummary.totals([streamed, steady], from: start, to: start.addingTimeInterval(7 * 86_400))
    #expect(totals.activities == 2 && totals.seconds == 3720 && totals.distanceM == 1000 && totals.tss == 50)
    let zones = TrainingSummary.timeInZones([streamed, steady], ftp: 250)
    #expect(zones[2] == 3660 && zones[5] == 60)
  }

  @Test func recordsBeatEarlierRidesOnly() {
    let old = Activity(id: "o", source: .zephyr, name: "Old", sport: .ride, startDate: start, durationSec: 3600,
                       meanMax: [60: 400, 300: 300])
    let new = Activity(id: "n", source: .zephyr, name: "New", sport: .ride, startDate: start.addingTimeInterval(40 * 86_400),
                       durationSec: 3600, meanMax: [60: 420, 300: 290, 1200: 260])
    let records = TrainingSummary.records([old, new], since: start.addingTimeInterval(30 * 86_400))
    #expect(records.map(\.seconds) == [60])
    #expect(records.first?.previous == 400)
  }

  @Test func streakCountsWeeksOnPlan() {
    #expect(TrainingSummary.streak([(400, 100), (400, 380), (400, 300), (420, 400)]) == 3)
    #expect(TrainingSummary.streak([(400, 380), (400, 100)]) == 0)
  }

  @Test func shuffleCyclesThroughSimilarWorkouts() throws {
    let start = try #require(WorkoutLibrary.template(id: "ss-2x20"))
    let minutes = start.durationMinutes()
    var seen = [start.family]
    var current = start
    for _ in 0..<4 {
      let next = try #require(WorkoutSuggester.next(after: current, minutes: minutes, variant: .outdoor))
      #expect(next.category == .sweetSpot && next.durationMinutes() <= minutes + 5)
      #expect(!seen.contains(next.family))
      seen.append(next.family)
      current = next
    }
    #expect(WorkoutSuggester.alternatives(to: try #require(WorkoutLibrary.template(id: "test-ramp")), minutes: 40, variant: .indoor).isEmpty)
  }
}
