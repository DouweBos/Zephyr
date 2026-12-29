import Foundation
import Testing
@testable import ZephyrKit

/// A race's field round you: one seed, one race, the same every time.
struct EventRaceTests {
  init() { TestCatalog.load() }

  struct Race {
    var group: GroupRide
    let route: Route
    var distance = 0.0
    var speed = 0.0
    let physics = RidePhysics(riderKg: 72)
    /// Each bot's power once a second, and the front rider's held W/kg.
    var power: [Int: [Double]] = [:]
    var pace: [Double] = []
    var dropped: [Double] = []

    init(routeID: String = "harbour-crit", laps: Int = 2, field: Int = 30, seed: UInt64 = 11, ftp: Double = 230,
         finish: RideEvent.Finish? = nil) {
      route = RouteLibrary.route(id: routeID)!
      let event = RideEvent(id: "test", kind: .race, name: "Test Race", start: .now, routeID: routeID, laps: laps, fieldSize: field,
                            finish: finish)
      group = GroupRide(event: event, route: route, yourKg: 72, yourFTP: ftp, at: 0, seed: seed)
    }

    /// You ride `watts(grade)` until you're over the line and `after` seconds more, or `limit` runs out.
    mutating func ride(limit: Double = 5400, after: Double = 90, dt: Double = 0.1, watts: (Double) -> Double) {
      var finishedAt: Double?
      var ticks = 0
      while Double(ticks) * dt < limit {
        let grade = route.smoothedGrade(at: distance)
        let power = watts(grade)
        group.step(route: route, distance: distance, speed: speed, power: power, dt: dt)
        speed = physics.advance(speed: speed, power: power, grade: grade, draft: group.you.draft, dt: dt)
        distance += speed * dt
        ticks += 1
        if ticks % 10 == 0 {
          for bot in group.bots { self.power[bot.id, default: []].append(bot.power) }
          pace.append(group.pacePartner?.holdWattsPerKg ?? 0)
          if let gap = group.racePosition()?.droppedSeconds { dropped.append(gap) }
        }
        if finishedAt == nil, group.run?.finishTimes[0] != nil { finishedAt = Double(ticks) * dt }
        if let finishedAt, Double(ticks) * dt - finishedAt > after { break }
      }
    }
  }

  /// Sitting in: about FTP on the flat, more up the climbs.
  static let bunchRace: Race = {
    var race = Race()
    race.ride { grade in 230 * (grade > 0.03 ? 1.2 : 0.97) }
    return race
  }()

  @Test func theSameSeedRunsTheSameRace() {
    var again = Race()
    again.ride { grade in 230 * (grade > 0.03 ? 1.2 : 0.97) }
    #expect(again.group.run?.finishOrder == Self.bunchRace.group.run?.finishOrder)
    #expect(again.group.run?.sprintPoints == Self.bunchRace.group.run?.sprintPoints)
  }

  @Test func theFieldIsDrawnRoundYourCategory() {
    let field = Race(field: 40).group
    #expect(field.bots.count == 40)
    #expect(field.you.category == .c)
    let own = field.bots.filter { $0.category == .c }.count
    #expect(own >= 22 && own <= 34)
    #expect(field.bots.allSatisfy { [.b, .c, .d].contains($0.category) })
    // The worlds draw fifteen of them.
    #expect(field.drawn.count == GroupRide.maxBots)
    // The pen lines up round you: as many ahead as behind, rows across the road, nobody far off.
    let ahead = field.bots.filter { $0.distance > field.you.distance }.count
    let behind = field.bots.filter { $0.distance < field.you.distance }.count
    #expect(abs(ahead - behind) <= 4)
    #expect(field.bots.allSatisfy { abs($0.distance - field.you.distance) <= 8 * GroupRide.penRowM })
    #expect(Set(field.bots.map(\.lane)).count >= 3)
  }

  @Test func theRollOutIsNeutralAndTheBunchRacesAtAboutFTP() throws {
    let race = Self.bunchRace
    // The roll-out under its ceiling, or your pace if you're ahead, then the race's pace and its surges.
    let fieldWkg = try #require(race.group.run?.fieldWkg)
    #expect(race.pace.prefix(20).allSatisfy { $0 <= max(fieldWkg * GroupRide.rollOutShare, 230 * 0.97 / 72) + 0.001 })
    #expect((race.pace.max() ?? 0) > (race.pace.dropFirst(120).min() ?? 0) * 1.2)
    // The riders who finished in the bunch rode it near FTP by NP: what a half-hour race costs [Events E1].
    let run = try #require(race.group.run)
    let finishers = race.group.bots.filter { $0.role == .group && run.finishTimes[$0.id] != nil }
    let intensity = finishers.compactMap { bot in TrainingLoad.normalizedPower(race.power[bot.id] ?? []).map { $0 / bot.ftp } }.sorted()
    let median = intensity[intensity.count / 2]
    #expect(median > 0.9 && median < 1.12)
  }

  @Test func theRollOutHoldsItsSpeedOnTheFlatAndKeepsMovingUpAClimb() throws {
    // On the flat the front rolls out at about 30 km/h.
    var flat = Race(routeID: "polder-loop", laps: 1)
    flat.ride(limit: 60) { _ in 150 }
    let front = try #require(flat.group.pacePartner)
    #expect(abs(front.speed - GroupRide.rollOutSpeed) < 1.5)
    // Starting on the Alpe's slopes it rides well over the old 2 W/kg, under the field's threshold.
    let route = try #require(RouteLibrary.route(id: "alpe-dhuez"))
    let foot = try #require(route.segments.first { $0.segment.kind == .climb }).startM + 600
    let event = RideEvent(id: "climb", kind: .race, name: "Test", start: .now, routeID: route.id, laps: 1, fieldSize: 20)
    var group = GroupRide(event: event, route: route, yourKg: 72, yourFTP: 230, at: foot, seed: 3)
    var distance = foot, speed = 0.0
    let physics = RidePhysics(riderKg: 72)
    for _ in 0..<600 {
      group.step(route: route, distance: distance, speed: speed, power: 150, dt: 0.1)
      speed = physics.advance(speed: speed, power: 150, grade: route.smoothedGrade(at: distance), draft: group.you.draft, dt: 0.1)
      distance += speed * 0.1
    }
    let climber = try #require(group.pacePartner)
    let run = try #require(group.run)
    #expect(climber.power / climber.kg > 2.1)
    #expect(climber.power / climber.kg <= run.fieldWkg * GroupRide.rollOutShare * 1.05)
  }

  @Test func aSummitFinishEndsAtTheTopOfTheClimb() throws {
    let route = try #require(RouteLibrary.route(id: "alpe-dhuez"))
    let top = try #require(route.summitM)
    let event = RideEvent(id: "summit", kind: .race, name: "Summit Showdown", start: .now, routeID: route.id, laps: 1, fieldSize: 20,
                          finish: .summit)
    #expect(event.isSummitFinish && abs(event.distanceM - top) < 1)
    // Joined as the app joins it: the pen behind the route's start, so the line is at the top.
    let pen = GroupRide.penAheadM(count: event.fieldSize)
    let group = GroupRide(event: event, route: route, yourKg: 72, yourFTP: 230, at: -pen, seed: 5)
    #expect(group.run?.isSummitFinish == true && abs((group.run?.finishM ?? 0) - top) < 1)
    // Its load: the climb raced to the top by the duration curve, about an hour for a C rider.
    let load = try #require(EventLoadEstimate.estimate(event, ftp: 230, kg: 72))
    #expect(load.minutes > 45 && load.minutes < 100)
    #expect(abs(load.intensityFactor - EventLoadEstimate.raceIntensity(minutes: Double(load.minutes))) < 0.01)
    // A longer race is paced easier than a crit.
    #expect((group.run?.paceScale ?? 1) < 1)
  }

  @Test func attackingInTheRollOutDoesNotGoClear() throws {
    var held = Race(laps: 1)
    let rollOut = try #require(held.group.run?.rollOutM)
    while held.distance < rollOut {
      let grade = held.route.smoothedGrade(at: held.distance)
      held.group.step(route: held.route, distance: held.distance, speed: held.speed, power: 400, dt: 0.1)
      held.speed = held.physics.advance(speed: held.speed, power: 400, grade: grade, draft: held.group.you.draft, dt: 0.1)
      held.distance += held.speed * 0.1
    }
    let front = try #require(held.group.pacePartner)
    // Without the hold the front would sit at 2 W/kg and you'd be away by the flag.
    #expect(held.distance - front.distance < held.speed * 5)
  }

  @Test func theWeakerRidersAreDroppedAndTheFinishRanksEveryone() throws {
    let race = Self.bunchRace
    let run = try #require(race.group.run)
    let finishers = Set(run.finishOrder)
    let weakest = race.group.bots.filter { $0.role == .group }.sorted { $0.ftp / $0.kg < $1.ftp / $1.kg }.prefix(3)
    #expect(weakest.contains { !finishers.contains($0.id) || (run.finishTimes[$0.id] ?? 0) > (run.finishTimes[run.finishOrder[0]] ?? 0) + 20 })
    let result = try #require(race.group.eventResult(eventID: "test"))
    #expect(result.place != nil && result.fieldSize == 31)
    #expect(result.rows.first?.place == 1 && result.rows.contains(where: \.isYou))
    #expect(result.categoryPlace.map { $0 <= result.place! } == true)
    // The front rider leaves the line to the sprinters.
    #expect(run.finishOrder.first != race.group.pacePartner?.id)
  }

  @Test func sprintAndKOMLinesScorePointsLapByLap() throws {
    let run = try #require(Self.bunchRace.group.run)
    #expect(run.lines.contains { $0.kind == .sprint } && run.lines.contains { $0.kind == .climb })
    #expect(run.lines.allSatisfy { Array($0.top.map(\.points).prefix(6)) == Array(EventPoints.line.prefix($0.top.count)) })
    #expect(Set(run.lines.map(\.lap)).count >= 2)
  }

  @Test func theFieldsMostPointsTakeTheJersey() throws {
    var group = Self.bunchRace.group
    let most = try #require(group.run?.sprintPoints.values.max())
    group.run?.sprintPoints[0] = most + 1
    group.run?.komPoints[0] = 0
    #expect(group.eventResult(eventID: "test")?.jerseys == [.sprint])
    // Tied on the most points, it's shared; one short, it isn't yours.
    group.run?.sprintPoints[0] = most
    #expect(group.eventResult(eventID: "test")?.jerseys == (most > 0 ? [.sprint] : []))
    group.run?.sprintPoints[0] = max(0, most - 1)
    #expect(group.eventResult(eventID: "test")?.jerseys == [])
  }

  @Test func sittingUpLosesTheBunch() {
    var race = Race(laps: 1)
    race.ride(limit: 300) { _ in 120 }
    #expect((race.dropped.last ?? 0) > 10)
    #expect(race.group.racePosition()?.isInBunch == false)
  }

  @Test func theWorldsKeepDrawingTheRidersNearestYou() {
    var race = Race(laps: 1, field: 40)
    race.ride(limit: 400) { _ in 120 }
    let you = race.group.you.distance
    let drawn = race.group.drawn
    let nearest = race.group.bots.filter(\.isOnRoad).map { abs($0.distance - you) }.sorted()[GroupRide.maxBots - 1]
    #expect(drawn.count == GroupRide.maxBots)
    #expect(drawn.allSatisfy { abs($0.distance - you) <= max(GroupRide.drawnKeepM, nearest) + 1 })
  }
}

struct EventCourseLayoutTests {
  @Test func archesStandAtTheStartAndFinishWithARacesPenBehindTheStart() throws {
    // A summit finish: its own arch at the top, the start's at the foot, the pen behind the start as deep as the field.
    let alpe = try #require(RouteLibrary.route(id: "alpe-dhuez"))
    let summit = RideEvent(id: "s", kind: .race, name: "Summit Showdown", start: .now, routeID: "alpe-dhuez", laps: 1, fieldSize: 24,
                           finish: .summit)
    let race = GroupRide(event: summit, route: alpe, yourKg: 72, yourFTP: 230, at: -GroupRide.penAheadM(count: 24), seed: 7)
    let run = try #require(race.run)
    let layout = EventCourseLayout(run: run, route: alpe, riders: race.riders.count)
    #expect(layout.gates.map(\.arch) == [.start, .finish])
    #expect(layout.gates.last?.metres == run.finishM && layout.gates.first?.metres == run.startM)
    let pen = try #require(layout.pen)
    #expect(pen.upperBound == run.startM && race.riders.allSatisfy { $0.distance >= pen.lowerBound })
    // A loop crit shares one arch; a group ride has no pen.
    let crit = try #require(RouteLibrary.route(id: "harbour-crit"))
    let loop = RideEvent(id: "c", kind: .race, name: "Harbour Crit City", start: .now, routeID: "harbour-crit", laps: 2, fieldSize: 24)
    let critRun = try #require(GroupRide(event: loop, route: crit, yourKg: 72, yourFTP: 230, at: 0, seed: 7).run)
    #expect(EventCourseLayout(run: critRun, route: crit, riders: 24).gates.map(\.arch) == [.startFinish])
    let social = RideEvent(id: "g", kind: .groupRide, name: "Coffee Ride", start: .now, routeID: "harbour-loop", laps: 1, fieldSize: 12)
    let loopRoute = try #require(RouteLibrary.route(id: "harbour-loop"))
    let groupRun = try #require(GroupRide(event: social, route: loopRoute, yourKg: 72, yourFTP: 230, at: 0, seed: 7).run)
    #expect(EventCourseLayout(run: groupRun, route: loopRoute, riders: 12).pen == nil)
  }
}
