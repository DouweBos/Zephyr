import Testing
@testable import ZephyrKit

struct PacePartnerLookTests {
  @Test func partnersWearTheirPacesColourOnAWhiteBike() {
    let looks = PacePartner.Pace.allCases.map(RiderLook.pacePartner)
    #expect(Set(looks.map(\.jersey)).count == PacePartner.Pace.allCases.count)
    #expect(looks.allSatisfy { $0.design == .yoke && $0.frame == .white && $0.fade == $0.jersey && $0.helmet == $0.jersey })
  }
}
