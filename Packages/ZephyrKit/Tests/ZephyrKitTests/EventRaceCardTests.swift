import Foundation
import Testing
@testable import ZephyrKit

/// What the race card reads beyond your place: the riders either side of you, the time to the line, and your rivals.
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

  @Test func rivalsAreOfferedByStrengthAndRaceOnTheCardAndInTheResult() throws {
    var race = EventRaceTests.Race(laps: 1, field: 30)
    let picks = try #require(race.group.rivalPicks())
    let yours = 230.0 / 72
    #expect(abs(picks.yourWattsPerKg - yours) < 0.001 && picks.rivals.isEmpty)
    #expect(!picks.around.isEmpty && !picks.easier.isEmpty && !picks.faster.isEmpty)
    #expect(picks.around.allSatisfy { abs($0.wattsPerKg / yours - 1) <= GroupRide.rivalAroundShare })
    #expect(picks.easier.allSatisfy { $0.wattsPerKg < yours } && picks.faster.allSatisfy { $0.wattsPerKg > yours })
    // Nearest your strength first in each band.
    #expect(picks.faster.map(\.wattsPerKg) == picks.faster.map(\.wattsPerKg).sorted())
    #expect(picks.easier.map(\.wattsPerKg) == picks.easier.map(\.wattsPerKg).sorted(by: >))
    // Pick one from around you and one faster, let one go again: the same seed offers the same riders.
    let close = picks.around[0], strong = picks.faster[0], easy = picks.easier[0]
    race.group.toggleRival(close.id)
    race.group.toggleRival(strong.id)
    race.group.toggleRival(easy.id)
    race.group.toggleRival(easy.id)
    race.group.toggleRival(0)
    #expect(race.group.rivalIDs == [close.id, strong.id])
    #expect(EventRaceTests.Race(laps: 1, field: 30).group.rivalPicks()?.around.first?.id == close.id)
    #expect(race.group.rivalPicks()?.rivals.map(\.id).sorted() == [close.id, strong.id].sorted())
    // On the card: their places and gaps, lit in the rider list.
    race.ride(limit: 300) { grade in 230 * (grade > 0.03 ? 1.2 : 0.97) }
    let position = try #require(race.group.racePosition())
    let gaps = try #require(position.rivals)
    let order = race.group.raceOrder()
    #expect(gaps.count == 2)
    for gap in gaps { #expect(order[gap.place - 1].id == gap.id) }
    #expect(race.group.standings(limit: 40).filter(\.isRival).map(\.id).sorted() == [close.id, strong.id].sorted())
    // In the result: who you beat over the line.
    race.ride(limit: 5400, after: 400) { grade in 230 * (grade > 0.03 ? 1.2 : 0.97) }
    let result = try #require(race.group.eventResult(eventID: "test"))
    let rivals = try #require(result.rivals)
    let yourPlace = try #require(result.place)
    #expect(rivals.count == 2)
    for rival in rivals { #expect(rival.beaten == (rival.place.map { yourPlace < $0 } ?? true)) }
  }

  @Test func rivalsAreForRacesOnly() {
    var ride = EventGroupRideTests.Ride()
    #expect(ride.group.rivalPicks() == nil)
    ride.group.toggleRival(1)
    #expect(ride.group.rivalIDs.isEmpty)
  }
}
