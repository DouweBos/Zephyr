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
          let road = TrainerDirector.Road(grade: grade, crr: surface.crr, draft: draft, difficulty: 0.5)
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
    let road = TrainerDirector.Road(grade: 0.06, crr: RoadSurface.cobbles.crr, draft: 0.31, difficulty: 0.5)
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
}
