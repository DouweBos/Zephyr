import Foundation
import Testing
@testable import ZephyrKit

/// What the race card reads beyond your place: the riders either side of you and the time to the line.
struct EventRaceCardTests {
  init() { TestCatalog.load() }

  @Test func theRidersEitherSideAndTheTimeToTheLine() throws {
    var race = EventRaceTests.Race(laps: 2, field: 24)
    race.ride(limit: 420) { grade in 230 * (grade > 0.03 ? 1.2 : 0.97) }
    let position = try #require(race.group.racePosition())
    let order = race.group.raceOrder()
    let mine = try #require(order.firstIndex { $0.isYou })
    // The named riders next to you in race order, ahead by a few seconds at most and behind likewise.
    let ahead = try #require(position.ahead), behind = try #require(position.behind)
    #expect(ahead.name == order[mine - 1].name && behind.name == order[mine + 1].name)
    #expect(ahead.gapSeconds >= 0 && behind.gapSeconds <= 0)
    // The time to the line is the distance to go at your pace so far.
    let eta = try #require(position.etaSeconds)
    let pace = (race.group.you.distance - (race.group.run?.yourStartM ?? 0)) / race.group.time
    #expect(abs(eta - position.metresToGo / pace) < 1)
    // Over the line there's no time to go; the riders either side are timed over it.
    race.ride(limit: 5400, after: 20) { grade in 230 * (grade > 0.03 ? 1.2 : 0.97) }
    let done = try #require(race.group.racePosition())
    #expect(done.finished && done.etaSeconds == nil)
    if let first = done.ahead, let run = race.group.run, let yours = run.finishTimes[0] {
      let theirs = try #require(race.group.riders.first { $0.name == first.name }.flatMap { run.finishTimes[$0.id] })
      #expect(abs(first.gapSeconds - (yours - theirs)) < 0.01)
    }
  }
}
