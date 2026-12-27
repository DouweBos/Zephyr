import Foundation
import Testing
@testable import ZephyrKit

struct PacePartnerTests {
  init() { TestCatalog.load() }

  @Test func partnersComeFromYourZones() {
    let partners = PacePartner.partners(ftp: 250, kg: 70)
    #expect(partners.map(\.pace) == PacePartner.Pace.allCases)
    #expect(partners.map(\.wattsPerKg) == [1.8, 2.4, 3.0, 3.2])
    for partner in partners {
      #expect(PowerZones.zone(forFraction: partner.pace.share).name.lowercased().hasPrefix(partner.pace == .sweetSpot ? "tempo" : partner.pace.rawValue))
    }
  }

  @Test func aSteadyEnduranceSessionGetsAPartnerAtItsTarget() throws {
    let steady = try #require(WorkoutLibrary.templates(in: .endurance).first { PacePartner.forWorkout($0, ftp: 250, kg: 70) != nil })
    let partner = try #require(PacePartner.forWorkout(steady, ftp: 250, kg: 70))
    let work = steady.steps(for: .indoor).filter { !$0.isRamp }
    #expect(partner.isWorkoutTarget && partner.pace == .endurance)
    #expect(work.allSatisfy { abs($0.target * 250 / 70 - partner.wattsPerKg) < 0.4 })
    #expect(try PacePartner.forWorkout(#require(WorkoutLibrary.templates(in: .threshold).first), ftp: 250, kg: 70) == nil)
  }

  @Test func thePartnerHoldsTheirWattsPerKgOnAnyRoad() throws {
    let route = try #require(RouteLibrary.route(id: "col-du-vent"))
    let partner = PacePartner(name: "Ansel Hart", wattsPerKg: 2.2, pace: .endurance)
    var rig = GroupRideVarietyTests.Rig(route: route, partner: partner)
    var flat: [Double] = [], climbing: [Double] = []
    rig.ride(seconds: 1200, dt: 0.1, each: { group in
      guard let held = group.pacePartner, group.time > 30 else { return }
      let grade = route.smoothedGrade(at: held.distance, ahead: 30)
      if abs(grade) < 0.01 { flat.append(held.wattsPerKg) }
      if grade > 0.05 { climbing.append(held.wattsPerKg) }
      // Riding a touch harder than them, so they never ease up to wait for you.
    }) { grade in 2.2 * 72 * PacePartner.shape(grade: grade) * 1.05 }
    let flatMean = flat.reduce(0, +) / Double(max(1, flat.count))
    #expect(abs(flatMean - 2.2) < 0.1)
    #expect(climbing.allSatisfy { $0 > 2.1 && $0 < 2.2 * 1.08 + 0.1 })
  }

  @Test func theGroupRidesWithThePartnerAndYouDraftThem() throws {
    let route = try #require(RouteLibrary.route(id: "polder-loop"))
    let partner = PacePartner(name: "Ansel Hart", wattsPerKg: 2.4, pace: .endurance)
    var rig = GroupRideVarietyTests.Rig(route: route, partner: partner)
    var drafted = 0.0, samples = 0.0
    // Away with them at their power, then sitting on their wheel for less: the partner leads, you ride in their draft.
    rig.ride(seconds: 15) { _ in 2.4 * 72 }
    rig.ride(seconds: 300, each: { drafted += $0.you.draft; samples += 1 }) { _ in 2.4 * 72 * 0.85 }
    let held = try #require(rig.group.pacePartner)
    let status = try #require(rig.group.partnerStatus)
    #expect(drafted / samples > 0.12)
    #expect(status.isWith && status.name == "Ansel Hart" && status.wattsPerKg == 2.4)
    #expect(rig.group.bots.filter { $0.role == .group && abs($0.distance - held.distance) < 30 }.count >= 3)
    // Ease off and the partner rides on with their group.
    rig.ride(seconds: 300) { _ in 80 }
    let ahead = try #require(rig.group.pacePartner)
    #expect(ahead.distance - rig.distance > 100)
    #expect(!(rig.group.partnerStatus?.isWith ?? true))
    #expect(rig.group.bots.filter { $0.role == .group && abs($0.distance - ahead.distance) < 30 }.count >= 3)
  }
}
