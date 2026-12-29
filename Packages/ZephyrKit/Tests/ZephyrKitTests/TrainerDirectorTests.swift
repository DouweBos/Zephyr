import Foundation
import Testing
@testable import ZephyrKit

struct TrainerDirectorTests {
  init() { TestCatalog.load() }

  private func vo2Player() throws -> WorkoutPlayer {
    var player = WorkoutPlayer(template: try #require(WorkoutLibrary.template(id: "vo2-5x4")), ftp: 300)
    player.skipInterval()
    return player
  }

  @Test func ergNeverHearsTheRoad() throws {
    let player = try vo2Player()
    var director = TrainerDirector()
    var sent: [TrainerCommand] = []
    // Climbs, descents, cobbles and every draft: while ERG holds, only the target and the road feel go out.
    for grade in stride(from: -0.1, through: 0.14, by: 0.01) {
      for surface in RoadSurface.allCases {
        for draft in [0.0, 0.2, 0.45] {
          let road = TrainerDirector.Road(grade: grade, crr: surface.crr, draft: draft)
          let control = TrainerDirector.control(player: player, road: road)
          sent += director.commands(for: control, feel: RoadFeel.on(surface, speed: 9))
        }
      }
    }
    #expect(sent.contains(.targetPower(player.targetWatts)))
    #expect(sent.filter { if case .targetPower = $0 { true } else { false } }.count == 1)
    #expect(!sent.contains { if case .simulation = $0 { true } else { false } })
    #expect(!sent.contains { if case .draft = $0 { true } else { false } })
    #expect(sent.contains { if case .roadFeel(let feel) = $0 { !feel.isOff } else { false } })
  }

  @Test func offErgAllOutAndEasedRideTheRoadInTheWorld() throws {
    var player = try vo2Player()
    let road = TrainerDirector.Road(grade: 0.06, crr: RoadSurface.cobbles.crr, draft: 0.31)
    player.toggleErg()
    #expect(TrainerDirector.control(player: player, road: road) == .road(grade: 0.03, crr: RoadSurface.cobbles.crr, draft: 0.3))
    // Indoors there's no road: off ERG the trainer is released.
    #expect(TrainerDirector.control(player: player, road: nil) == .released)
    player.toggleErg()
    let sprint = try #require(WorkoutLibrary.template(id: "test-ftp20"))
    var allOut = WorkoutPlayer(template: sprint, ftp: 250)
    while allOut.current?.allOut != true { allOut.skipInterval() }
    #expect(allOut.ergStatus == .allOut)
    #expect(TrainerDirector.control(player: allOut, road: road) == .road(grade: 0.03, crr: RoadSurface.cobbles.crr, draft: 0.3))
    #expect(TrainerDirector.control(player: player, road: road, paused: true) == .released)
  }

  @Test func descentsEaseFurtherAndStopAtAFloor() {
    func grade(_ road: Double) -> Double {
      TrainerDirector.trainerGrade(.init(grade: road, crr: 0.004, draft: 0))
    }
    #expect(grade(0.08) == 0.04, "climbs: the difficulty alone")
    #expect(abs(grade(-0.04) - -0.01) < 1e-9, "a quarter of a gentle descent")
    #expect(grade(-0.12) == TrainerFeel.descentFloor, "never steeper than the floor")
  }

  @Test func theRoadIsResentOnlyWhenItChanges() {
    var director = TrainerDirector()
    let first = director.commands(for: .road(grade: 0.02, crr: 0.004, draft: 0))
    #expect(first == [.draft(0), .simulation(grade: 0.02, crr: 0.004)])
    #expect(director.commands(for: .road(grade: 0.021, crr: 0.004, draft: 0)).isEmpty)
    #expect(director.commands(for: .road(grade: 0.023, crr: 0.004, draft: 0)) == [.simulation(grade: 0.023, crr: 0.004)])
    #expect(director.commands(for: .road(grade: 0.023, crr: 0.004, draft: 0.2)) == [.draft(0.2)])
    #expect(director.commands(for: .erg(250)) == [.targetPower(250)])
    #expect(director.commands(for: .erg(250)).isEmpty)
    // Back on the road after ERG, the draft and grade are written again.
    #expect(director.commands(for: .road(grade: 0.023, crr: 0.004, draft: 0.2)) == [.draft(0.2), .simulation(grade: 0.023, crr: 0.004)])
    #expect(director.commands(for: .released) == [.targetPower(nil)])
    #expect(director.commands(for: .released, feel: .off) == [.roadFeel(.off)])
  }

  @Test func collapsingCadenceEasesErgUntilTheLegsSpinAgain() throws {
    var player = try vo2Player()
    let target = try #require(player.ergWatts)
    for _ in 0..<2 { player.observe(power: 200, cadence: 40); player.advance() }
    #expect(player.ergWatts == target)
    player.observe(power: 150, cadence: 38)
    #expect(player.ergStatus == .eased)
    #expect(player.ergWatts == nil)
    // The workout's target still shows while ERG is eased.
    #expect(player.targetWatts == target)
    player.observe(power: 150, cadence: 70)
    #expect(player.ergWatts == nil)
    player.observe(power: 150, cadence: 72)
    #expect(player.ergWatts == target)
  }

  @Test func aLowCadenceStepComesBackToErgJustUnderItsCadence() throws {
    var player = WorkoutPlayer(template: try #require(WorkoutLibrary.template(id: "torque-3x1")), ftp: 250)
    while player.current?.cadence != 60 { player.skipInterval() }
    #expect(player.resumeCadence == 55)
    for _ in 0..<3 { player.observe(power: 150, cadence: 35); player.advance() }
    #expect(player.ergStatus == .eased)
    // 54 rpm is short of it; 55 rpm held for 2 s brings ERG back.
    player.observe(power: 200, cadence: 54)
    player.observe(power: 200, cadence: 55)
    #expect(player.ergStatus == .eased)
    player.observe(power: 200, cadence: 55)
    #expect(player.ergStatus == .holding)
  }

  @Test func aStepWithoutACadenceComesBackAt65() throws {
    var player = try vo2Player()
    #expect(player.current?.cadence == nil)
    #expect(player.resumeCadence == WorkoutPlayer.recoverCadence)
  }

  @Test func aRampTestIsNeverEased() throws {
    var player = WorkoutPlayer(template: try #require(WorkoutLibrary.template(id: "test-ramp")), ftp: 250)
    while player.current?.kind != .interval { player.skipInterval() }
    for _ in 0..<5 { player.observe(power: Double(player.targetWatts ?? 0), cadence: 40); player.advance() }
    #expect(player.ergStatus == .holding)
  }

  @Test func switchingModesRampsOverFiveSecondsWithoutASpike() {
    // Into ERG from 150 W towards a 190 W target: a fifth of the way each second, never past the target.
    var handover = TrainerHandover(fromWatts: 150)
    var watts: [Int] = []
    while !handover.isDone {
      if case .erg(let w) = handover.shape(.erg(190)) { watts.append(w) }
      handover.step()
    }
    if case .erg(let w) = handover.shape(.erg(190)) { watts.append(w) }
    #expect(watts == [150, 158, 166, 174, 182, 190])
    #expect(TrainerHandover.seconds == 5)
    // Onto the road up a 6% climb: the grade climbs from flat, the surface and draft go straight through.
    var road = TrainerHandover(fromWatts: 250)
    #expect(road.shape(.road(grade: 0.06, crr: 0.006, draft: 0.3)) == .road(grade: 0, crr: 0.006, draft: 0.3))
    road.step()
    road.step()
    #expect(road.shape(.road(grade: 0.06, crr: 0.006, draft: 0.3)) == .road(grade: 0.024, crr: 0.006, draft: 0.3))
    #expect(road.shape(.released) == .released)
    // A director fed the ramp writes each new target, so the trainer follows it second by second.
    var director = TrainerDirector()
    var ramp = TrainerHandover(fromWatts: 160)
    var targets = 0
    for _ in 0...TrainerHandover.seconds {
      targets += director.commands(for: ramp.shape(.erg(200))).filter { if case .targetPower = $0 { true } else { false } }.count
      ramp.step()
    }
    #expect(targets == TrainerHandover.seconds + 1)
  }

  @Test func aBigJumpIntoATargetHandsOverForLonger() {
    // A 120 W recovery spin into a 320 W VO2max target: 200 W of jump adds 4 s to the 5.
    var handover = TrainerHandover(fromWatts: 120)
    var watts: [Int] = []
    while !handover.isDone {
      if case .erg(let w) = handover.shape(.erg(320)) { watts.append(w) }
      handover.step()
    }
    #expect(handover.length == 9 && watts.count == 9)
    #expect(zip(watts, watts.dropFirst()).allSatisfy { $1 > $0 && $1 - $0 <= 23 })
    #expect(handover.shape(.erg(320)) == .erg(320))
    // Never past 10 s however far the jump; under 50 W, and onto the road, it stays at 5 s.
    #expect(TrainerHandover.seconds(from: 100, to: 600) == 10)
    #expect(TrainerHandover.seconds(from: 200, to: 240) == 5)
    var road = TrainerHandover(fromWatts: 100)
    _ = road.shape(.road(grade: 0.08, crr: 0.004, draft: 0))
    #expect(road.length == 5)
  }

  @Test func aRideSplitsIntoLapsAndWeighsAPartOnItsOwn() {
    var recorder = RideRecorder(startDate: Date(timeIntervalSince1970: 0))
    for second in 0..<600 { recorder.record(power: second < 300 ? 120 : 280, heartRate: 140, cadence: 90) }
    let laps = recorder.laps(at: [300, 300, 900])
    #expect(laps.map(\.startSec) == [0, 300])
    #expect(laps.map(\.durationSec) == [300, 300])
    #expect(laps.map(\.avgPower) == [120, 280])
    let hard = recorder.load(over: 300..<600, ftp: 280, profile: Fixtures.athlete) ?? 0
    let easy = recorder.load(over: 0..<300, ftp: 280, profile: Fixtures.athlete) ?? 0
    let whole = recorder.activity(name: "", sessionID: nil, ftp: 280, profile: Fixtures.athlete).tss ?? 0
    #expect(hard > easy * 3)
    // NP weighs the hard half more on its own than inside the whole, so the parts add up only roughly.
    #expect(abs(hard + easy - whole) < whole * 0.25)
  }
}
