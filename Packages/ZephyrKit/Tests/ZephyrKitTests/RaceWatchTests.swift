import Foundation
import Testing
@testable import ZephyrKit

/// Watching the rest of a race after your line: who the camera follows, the riders drawn round them, and the results.
struct RaceWatchTests {
  init() { TestCatalog.load() }

  /// A strong ride over the line with most of the field still racing.
  static func finishedEarly() -> EventRaceTests.Race {
    var race = EventRaceTests.Race(laps: 1, field: 30)
    race.ride(limit: 5400, after: 0) { grade in 330 * (grade > 0.03 ? 1.2 : 1) }
    return race
  }

  /// Steps the field on with you spinning easy past the line.
  static func rideOn(_ race: inout EventRaceTests.Race, seconds: Double, watch: inout RaceWatch) {
    let dt = 0.1
    for k in 1...Int(seconds / dt) {
      race.group.step(route: race.route, distance: race.distance, speed: race.speed, power: 100, dt: dt)
      race.speed = race.physics.advance(speed: race.speed, power: 100, grade: race.route.smoothedGrade(at: race.distance),
                                        draft: 0, dt: dt)
      race.distance += race.speed * dt
      if k % 10 == 0 { watch.update(in: race.group) }
    }
  }

  @Test func theLeaderAndTheNextToFinishAreTheFrontOfThoseStillRacing() throws {
    let race = Self.finishedEarly()
    #expect(race.group.hasFinished(0))
    let racing = race.group.stillRacing
    #expect(racing.count > 10 && !racing.contains(where: \.isYou))
    let leader = RaceWatch(.leader, in: race.group)
    #expect(leader.riderID == racing.first?.id)
    let next = RaceWatch(.nextToFinish, in: race.group)
    let run = try #require(race.group.run)
    let soonest = racing.min { ($0.finishM(run) / max($0.speed, 1)) < ($1.finishM(run) / max($1.speed, 1)) }
    #expect(next.riderID == soonest?.id)
  }

  @Test func rivalsCycleInRaceOrderAndWithoutOneItsTheLeader() {
    var race = Self.finishedEarly()
    var watch = RaceWatch(.rival, in: race.group)
    #expect(watch.target == .leader)
    let racing = race.group.stillRacing
    race.group.toggleRival(racing[4].id)
    race.group.toggleRival(racing[1].id)
    watch.follow(.rival, in: race.group)
    #expect(watch.target == .rival && watch.riderID == racing[1].id)
    watch.follow(.rival, in: race.group)
    #expect(watch.riderID == racing[4].id)
    watch.follow(.rival, in: race.group)
    #expect(watch.riderID == racing[1].id)
  }

  @Test func aPickedRiderAndStepsAlongTheField() {
    let race = Self.finishedEarly()
    let racing = race.group.stillRacing
    var watch = RaceWatch(.rider(racing[3].id), in: race.group)
    #expect(watch.riderID == racing[3].id)
    watch.step(ahead: true, in: race.group)
    #expect(watch.riderID == racing[2].id && watch.target == .rider(racing[2].id))
    watch.step(ahead: false, in: race.group)
    watch.step(ahead: false, in: race.group)
    #expect(watch.riderID == racing[4].id)
    // You can't be watched: you're the one watching.
    watch.follow(.rider(0), in: race.group)
    #expect(watch.riderID == racing[4].id)
  }

  @Test func aRiderOverTheLineIsHeldThenTheCameraMovesOn() throws {
    var race = Self.finishedEarly()
    let first = try #require(race.group.stillRacing.first?.id)
    var watch = RaceWatch(.rider(first), in: race.group)
    var crossed: Double?
    // Until the rider picked is in, then the hold, then the leader of those left.
    while crossed == nil, race.group.time < 5400 {
      Self.rideOn(&race, seconds: 1, watch: &watch)
      if race.group.hasFinished(first) { crossed = race.group.time }
    }
    #expect(watch.riderID == first)
    Self.rideOn(&race, seconds: RaceWatch.holdS - 2, watch: &watch)
    #expect(watch.riderID == first)
    Self.rideOn(&race, seconds: 3, watch: &watch)
    if !race.group.raceIsOver {
      // The new leader may be over the line too by now, a wheel behind in the same sprint.
      #expect(watch.target == .leader && watch.riderID != nil && watch.riderID != first)
    }
  }

  @Test func theResultsFillInLiveUntilTheLastRiderIsIn() throws {
    var race = Self.finishedEarly()
    var watch = RaceWatch(.leader, in: race.group)
    let early = try #require(watch.status(in: race.group))
    #expect(early.rows.count == race.group.riders.count && early.racing > 0 && !early.isOver)
    #expect(early.rows.first { $0.isYou }?.seconds != nil)
    #expect(early.rows.filter(\.isWatched).count == 1 && early.rows.first(where: \.isWatched)?.seconds == nil)
    var finishedSeen = early.rows.filter { $0.seconds != nil }.count
    while !watch.isDone(in: race.group), race.group.time < 7200 {
      Self.rideOn(&race, seconds: 10, watch: &watch)
      let now = try #require(watch.status(in: race.group))
      let finished = now.rows.filter { $0.seconds != nil }.count
      #expect(finished >= finishedSeen)
      finishedSeen = finished
      // The rider followed is never over the line for longer than the hold while others still race.
      if !now.isOver, let id = watch.riderID, race.group.hasFinished(id) { #expect(now.finished) }
    }
    let last = try #require(watch.status(in: race.group))
    #expect(last.isOver && last.rows.allSatisfy { $0.seconds != nil })
  }

  @Test func theRidersDrawnGatherRoundTheRiderWatched() throws {
    var race = EventRaceTests.Race(laps: 1, field: 40)
    race.ride(limit: 5400, after: 0) { grade in 330 * (grade > 0.03 ? 1.2 : 1) }
    let last = try #require(race.group.stillRacing.last)
    #expect(!race.group.drawn.contains { $0.id == last.id } || race.group.riders.count - 1 <= GroupRide.maxBots)
    race.group.focus(on: last.id)
    #expect(race.group.drawn.contains { $0.id == last.id })
    #expect(race.group.focusID == last.id)
    race.group.focus(on: nil)
    #expect(race.group.focusID == nil)
  }
}

private extension GroupRider {
  func finishM(_ run: EventRun) -> Double { max(0, run.finishM - distance) }
}
