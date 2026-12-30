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

}
