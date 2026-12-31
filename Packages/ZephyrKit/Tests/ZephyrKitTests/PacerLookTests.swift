import Testing
@testable import ZephyrKit

struct PacerLookTests {
  init() { TestCatalog.load() }

  @Test func pacersWearTheirOwnColourOnAWhiteBike() {
    let looks = (0..<6).map(RiderLook.pacer)
    #expect(Set(looks.map(\.jersey)).count == 6)
    #expect(looks.allSatisfy { $0.design == .yoke && $0.frame == .white && $0.fade == $0.jersey && $0.helmet == $0.jersey })
  }

  @Test @MainActor func aSteadySessionHasATargetAndAnIntervalSessionNone() throws {
    let steady = try #require(WorkoutLibrary.templates(in: .endurance).first { Pacer.steadyTarget($0, ftp: 250, kg: 70) != nil })
    let target = try #require(Pacer.steadyTarget(steady, ftp: 250, kg: 70))
    let work = steady.steps(for: .indoor).filter { !$0.isRamp }
    #expect(work.allSatisfy { abs($0.target * 250 / 70 - target) < 0.4 })
    #expect(try Pacer.steadyTarget(#require(WorkoutLibrary.templates(in: .threshold).first), ftp: 250, kg: 70) == nil)
  }

  @Test func theWorldsRidersEachWearTheirOwnKitAndNeverThePacersSignature() {
    let kits = (0..<39).map(RiderLook.worldKit)
    let distinct = Set(kits.map { "\($0.jersey)-\($0.accent)-\($0.design)-\($0.frame)" })
    #expect(distinct.count == kits.count)
    #expect(Set(kits.map(\.jersey)).count >= 10 && Set(kits.map(\.frame)).count >= 6)
    #expect(kits.allSatisfy { $0.design != .yoke })
  }

  @Test func theWorldsRidersWearHairOfTheirOwnByTheirBody() {
    let kits = (0..<39).map(RiderLook.worldKit)
    let women = kits.filter { $0.build == .woman }.map(\.wornHairStyle)
    let men = kits.filter { $0.build != .woman }.map(\.wornHairStyle)
    #expect(Set(women) == [.ponytail, .bob])
    #expect(Set(men) == [.crewCut, .swept, .tousled])
  }
}
