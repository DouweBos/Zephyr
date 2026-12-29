import Foundation
import Testing
@testable import ZephyrKit

struct RiderLookTests {
  @Test func theLookTravelsWithTheProfile() throws {
    var profile = AthleteProfile()
    #expect(profile.riderLook == .standard)
    profile.look = RiderLook(build: .woman, skin: .deep, hair: .blond, jersey: .red, accent: .black, design: .chevron,
                             sponsor: .klimmer, rims: .deep, tanWalls: true)
    let decoded = try JSONDecoder().decode(AthleteProfile.self, from: JSONEncoder().encode(profile))
    #expect(decoded.look == profile.look)
    #expect(decoded.riderLook.build == .woman)
  }

  @Test func aProfileSavedBeforeTheGarageHasTheStandardLook() throws {
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(AthleteProfile())) as! [String: Any]
    json["look"] = nil
    let decoded = try JSONDecoder().decode(AthleteProfile.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(decoded.look == nil)
    #expect(decoded.riderLook == .standard)
  }

  @Test func rimDepthsAreThreeRealSizes() {
    #expect(RiderLook.Rims.allCases.map(\.millimetres) == [30, 50, 80])
  }

  @Test func hairStyleIsAChoiceOfItsOwnForAnyBody() throws {
    // Until one's chosen each body wears its own; a chosen style stays whatever body follows, and syncs.
    #expect(RiderLook.Build.allCases.map { RiderLook(build: $0).wornHairStyle } == [.crewCut, .swept, .ponytail, .tousled])
    var look = RiderLook(build: .woman)
    look.hairStyle = .bob
    look.build = .sprinter
    #expect(look.wornHairStyle == .bob)
    #expect(try JSONDecoder().decode(RiderLook.self, from: JSONEncoder().encode(look)).wornHairStyle == .bob)
    #expect(RiderLook.HairStyle.allCases.count >= 4)
  }
}
